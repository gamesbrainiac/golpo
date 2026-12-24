// Live mode of the harness (task REF-514, harness only: the app has no such option): the transport and the sign-in
// sheet that let the conformance suite run against a real service on this machine, the mock store started as plain
// Node (`make mock-store-node`, port 8443, development certificate authority).
//
// The plugin's requests keep the app's rules (mock-fetch.ts checks https, the allowlist and port 443 in the URL
// before any transport runs). Only the connection differs: a name listed in `hosts` is connected to its mapped
// loopback address and port, with the real name as the TLS server name and Host header, so the service's
// certificate is verified against the given development CA exactly as a client with that CA would. Nothing is
// resolved through DNS, `/etc/hosts` or sudo. A name that is not listed is refused, and a mapping to anything but a
// loopback address is refused when the options are read, so a plugin can reach nothing beyond the listed services.
import { Buffer } from 'node:buffer';
import { readFileSync } from 'node:fs';
import { request } from 'node:https';
import { dirname, resolve } from 'node:path';
import { FetchFailure, type HopResponse, type LiveTransport } from './mock-fetch.js';
import { decode, mapError } from './vetted-transport.js';

export const LIVE_CONFIG_FORMAT = 1;

export class LiveConfigError extends Error {
  override readonly name = 'LiveConfigError';
}

export interface LiveTarget {
  readonly address: string;
  readonly port: number;
}

export interface LiveOptions {
  /** PEM text of the certificate authority the service's certificate must chain to. */
  readonly ca: string;
  /** Plugin-visible host name (port 443) to the loopback address and port it is served on. */
  readonly hosts: Readonly<Record<string, LiveTarget>>;
  /** The seeded account the sign-in sheet signs in with. */
  readonly signIn?: { readonly username: string; readonly password: string };
}

const network = (reason: string): FetchFailure => new FetchFailure('network', reason);
const isLoopback = (a: string): boolean => a === '::1' || /^127\.\d{1,3}\.\d{1,3}\.\d{1,3}$/.test(a);

/** Parses the text of a live configuration file (`live.json`); the CA path is relative to `file`. */
export function parseLiveConfig(text: string, file: string): LiveOptions {
  const fail = (m: string): never => {
    throw new LiveConfigError(`${file}: ${m}`);
  };
  let doc: unknown;
  try {
    doc = JSON.parse(text);
  } catch {
    return fail('not valid JSON');
  }
  const o = doc as { format?: unknown; ca?: unknown; hosts?: unknown; signIn?: unknown };
  if (typeof doc !== 'object' || doc === null || o.format !== LIVE_CONFIG_FORMAT) return fail(`expected an object with "format": ${LIVE_CONFIG_FORMAT}`);
  if (typeof o.ca !== 'string' || o.ca === '') return fail('"ca" must be the path of the development CA certificate (PEM, never a private key)');
  const caFile = resolve(dirname(file), o.ca);
  let ca: string;
  try {
    ca = readFileSync(caFile, 'utf8');
  } catch {
    return fail(`cannot read the CA certificate ${caFile} (for the mock store: sh tools/mock-store/pki/gen.sh)`);
  }
  if (!ca.includes('BEGIN CERTIFICATE') || /PRIVATE KEY/.test(ca)) return fail(`${caFile} must hold certificates only`);
  if (typeof o.hosts !== 'object' || o.hosts === null || Object.keys(o.hosts).length === 0) return fail('"hosts" must map a host name to "address:port"');
  const hosts: Record<string, LiveTarget> = {};
  for (const [name, value] of Object.entries(o.hosts)) {
    const m = typeof value === 'string' ? /^(.+):(\d{1,5})$/.exec(value) : null;
    if (m === null) return fail(`hosts.${name}: expected "address:port"`);
    const address = m[1] as string;
    const port = Number(m[2]);
    if (!isLoopback(address)) return fail(`hosts.${name}: ${address} is not a loopback address; live mode reaches this machine only`);
    if (port < 1 || port > 65535) return fail(`hosts.${name}: bad port`);
    hosts[name.toLowerCase()] = { address, port };
  }
  const s = o.signIn as { username?: unknown; password?: unknown } | undefined;
  if (s !== undefined && (typeof s !== 'object' || s === null || typeof s.username !== 'string' || typeof s.password !== 'string')) {
    return fail('"signIn" must be { "username": ..., "password": ... }');
  }
  return { ca, hosts, ...(s === undefined ? {} : { signIn: { username: s.username as string, password: s.password as string } }) };
}

/** A LiveTransport that connects the listed names to their loopback targets and verifies TLS against `options.ca`. */
export function liveTransport(options: LiveOptions): LiveTransport {
  return (req, limits) =>
    new Promise<HopResponse>((done, fail) => {
      const url = new URL(req.url);
      const target = options.hosts[url.hostname.toLowerCase()];
      if (url.protocol !== 'https:') return fail(network('insecure-scheme'));
      if (target === undefined) return fail(network('dns-failed'));
      let settled = false;
      const finish = (error: unknown, value?: HopResponse): void => {
        if (settled) return;
        settled = true;
        clearTimeout(timer);
        if (error === undefined) done(value as HopResponse);
        else fail(mapError(error));
      };
      const timer = setTimeout(() => {
        finish(network('timeout'));
        r.destroy();
      }, limits.deadlineMs);
      const r = request(
        {
          host: target.address,
          port: target.port,
          path: `${url.pathname}${url.search}`,
          method: req.method,
          headers: { ...req.headers, host: url.hostname },
          servername: url.hostname,
          ca: options.ca,
          rejectUnauthorized: true,
        },
        (res) => {
          const chunks: Buffer[] = [];
          let total = 0;
          res.on('data', (chunk: Buffer) => {
            total += chunk.length;
            if (total > limits.maxBytes) {
              finish(network('response-too-large'));
              r.destroy();
              return;
            }
            chunks.push(chunk);
          });
          res.on('error', (e) => finish(e));
          res.on('end', () => {
            try {
              const headers: Record<string, string[]> = {};
              for (let i = 0; i + 1 < res.rawHeaders.length; i += 2) {
                (headers[(res.rawHeaders[i] as string).toLowerCase()] ??= []).push(res.rawHeaders[i + 1] as string);
              }
              const body = decode(Buffer.concat(chunks), headers['content-encoding']?.join(','));
              finish(undefined, { status: res.statusCode ?? 0, headers, body: Uint8Array.from(body) });
            } catch (e) {
              finish(e);
            }
          });
        },
      );
      r.on('error', (e) => finish(e));
      if (req.body !== undefined) r.write(req.body);
      r.end();
    });
}

/**
 * What a browser does on the store's sign-in page, for the conformance run: GET the page the plugin asked for, post the
 * seeded account's credentials with the page's form token to the same address, and return the callback address of the
 * 303 answer, as the host's sign-in sheet does. Undefined when the store did not answer with a page and a redirect.
 */
export async function liveSignInCallback(
  transport: LiveTransport,
  url: string,
  signIn: { readonly username: string; readonly password: string },
  limits: { readonly maxBytes: number; readonly deadlineMs: number },
): Promise<string | undefined> {
  const agent = { 'user-agent': 'golpo-plugin-test (live sign-in sheet)' };
  const page = await transport({ method: 'GET', url, headers: agent, body: undefined }, limits);
  const token = /name="form_token" value="([^"]*)"/.exec(Buffer.from(page.body).toString('utf8'))?.[1];
  if (page.status !== 200 || token === undefined) return undefined;
  const form = new URLSearchParams({ username: signIn.username, password: signIn.password, form_token: token }).toString();
  const posted = await transport(
    { method: 'POST', url, headers: { ...agent, 'content-type': 'application/x-www-form-urlencoded' }, body: Uint8Array.from(Buffer.from(form)) },
    limits,
  );
  return posted.status === 303 ? posted.headers['location']?.[0] : undefined;
}
