// Record mode's default transport (task REF-113): one real HTTPS request, with
// the app's address rule applied to the very address it connects to.
//
// REF-112's `nodeTransport` (Node's fetch) resolves and connects on its own, so
// nothing stopped an allowlisted name that resolves to 127.0.0.1, a LAN
// address or 169.254.169.254 from being reached by plugin code in record mode
// on the author's machine. This transport resolves the name itself, refuses
// the request with `network` reason `address-not-allowed` unless every address
// is public (address-policy.ts, the app's rule and vectors), and connects only
// to a vetted address (Node's `lookup` hook of the socket), so a second DNS
// answer cannot swap in another address. Redirects are left to the caller
// (mock-fetch.ts follows them hop by hop under the app's rules).
import { Buffer } from 'node:buffer';
import { lookup as dnsLookup } from 'node:dns';
import type { LookupAddress, LookupAllOptions, LookupOneOptions } from 'node:dns';
import { request } from 'node:https';
import { brotliDecompressSync, gunzipSync, inflateSync } from 'node:zlib';
import { vetAddresses } from './address-policy.js';
import { FetchFailure, type HopResponse, type LiveTransport } from './mock-fetch.js';

/** Resolves a host name to every address (the system resolver by default). */
export type Resolver = (host: string) => Promise<readonly LookupAddress[]>;

const systemResolver: Resolver = (host) =>
  new Promise((resolve, reject) => {
    dnsLookup(host, { all: true, verbatim: true }, (err, addresses) => (err === null ? resolve(addresses) : reject(err)));
  });

const network = (reason: string): FetchFailure => new FetchFailure('network', reason);

export function mapError(e: unknown): FetchFailure {
  if (e instanceof FetchFailure) return e;
  const code = typeof (e as { code?: unknown } | null)?.code === 'string' ? (e as { code: string }).code : '';
  if (code === 'ENOTFOUND' || code === 'EAI_AGAIN' || code === 'ENODATA') return network('dns-failed');
  if (['ECONNREFUSED', 'ECONNRESET', 'EHOSTUNREACH', 'ENETUNREACH', 'ETIMEDOUT', 'EPIPE'].includes(code)) return network('connect-failed');
  if (/CERT|TLS|SSL|ERR_TLS/i.test(code)) return network('tls-failed');
  return network('protocol-error');
}

export function decode(body: Buffer, encoding: string | undefined): Buffer {
  switch ((encoding ?? '').trim().toLowerCase()) {
    case '':
    case 'identity':
      return body;
    case 'gzip':
    case 'x-gzip':
      return gunzipSync(body);
    case 'deflate':
      return inflateSync(body);
    case 'br':
      return brotliDecompressSync(body);
    default:
      throw network('protocol-error');
  }
}

/**
 * A LiveTransport that vets every resolved address before it connects and connects only to a vetted one. `resolve`
 * replaces the system resolver (tests).
 */
export function vettedTransport(options: { resolve?: Resolver } = {}): LiveTransport {
  const resolve = options.resolve ?? systemResolver;
  return (req, limits) =>
    new Promise<HopResponse>((done, fail) => {
      const url = new URL(req.url);
      if (url.protocol !== 'https:') {
        fail(network('insecure-scheme'));
        return;
      }
      let settled = false;
      const finish = (error: unknown, value?: HopResponse): void => {
        if (settled) return;
        settled = true;
        clearTimeout(timer);
        if (error === undefined) done(value as HopResponse);
        else fail(mapError(error));
      };
      // Vetted before the socket asks for an address, so the refusal is ours and nothing is connected.
      const vetted = resolve(url.hostname.replace(/^\[|\]$/g, '')).then((addresses) => {
        const refusal = vetAddresses(addresses.map((a) => a.address));
        if (refusal !== undefined) throw network(refusal);
        return addresses;
      });
      const lookup = (
        _host: string,
        opts: LookupOneOptions | LookupAllOptions,
        callback: (err: NodeJS.ErrnoException | null, address: string | LookupAddress[], family?: number) => void,
      ): void => {
        vetted.then(
          (addresses) => {
            if (opts.all === true) callback(null, [...addresses]);
            else callback(null, (addresses[0] as LookupAddress).address, (addresses[0] as LookupAddress).family);
          },
          (e: unknown) => callback(e as NodeJS.ErrnoException, ''),
        );
      };
      const timer = setTimeout(() => {
        finish(network('timeout'));
        r.destroy();
      }, limits.deadlineMs);
      const r = request(
        url,
        { method: req.method, headers: { ...req.headers }, lookup: lookup as never, servername: url.hostname },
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
                const name = (res.rawHeaders[i] as string).toLowerCase();
                (headers[name] ??= []).push(res.rawHeaders[i + 1] as string);
              }
              const body = decode(Buffer.concat(chunks), headers['content-encoding']?.join(','));
              if (body.length > limits.maxBytes) throw network('response-too-large');
              finish(undefined, { status: res.statusCode ?? 0, headers, body: Uint8Array.from(body) });
            } catch (e) {
              finish(e);
            }
          });
        },
      );
      r.on('error', (e) => finish(e));
      vetted.catch((e: unknown) => {
        finish(e);
        r.destroy();
      });
      if (req.body !== undefined) r.write(req.body);
      r.end();
    });
}
