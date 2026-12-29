import { X509Certificate } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { createServer } from 'node:http';
import type { IncomingMessage, Server as HttpServer, ServerResponse } from 'node:http';
import { createServer as createSecureServer } from 'node:https';
import type { Server as HttpsServer } from 'node:https';
import type { AddressInfo } from 'node:net';
import { join } from 'node:path';
import { createSecureContext } from 'node:tls';
import type { SecureContext, TLSSocket } from 'node:tls';
import { configFromEnv, packageDir } from './config.ts';
import type { Config } from './config.ts';
import { ContentProtection } from './content/index.ts';
import { FIXTURE_HOSTS, isFixtureHost, loadFixtures, serveFixture } from './fixtures.ts';
import type { FixtureSet } from './fixtures.ts';
import { applyApiFaults } from './http/api-faults.ts';
import { HttpError, errorBody } from './http/errors.ts';
import { sendJson } from './http/json.ts';
import { Router } from './http/router.ts';
import { guardConnections, peerCheck } from './peers.ts';
import { routeModules } from './routes/index.ts';
import type { RouteModule, Service } from './service.ts';
import { loadSeed } from './state/seed.ts';
import type { Seed } from './state/seed.ts';
import { Store, systemClock } from './state/store.ts';
import type { Clock } from './state/store.ts';

export interface AppOptions extends Partial<Config> {
  /** Time source for expiry logic; defaults to the system clock. */
  clock?: Clock;
  /** An already loaded seed (tests); defaults to loading `seedDir`. */
  seed?: Seed;
  /** Receives one line per request: `METHOD /path status Nms`. Never headers, queries or bodies. Default: silent. */
  log?: (line: string) => void;
  /** Route modules added after the built-in ones (tests use it for probe routes). */
  extraModules?: readonly RouteModule[];
}

export interface RunningApp {
  /** Base URL such as `https://127.0.0.1:41233` (`http:` only in the plain-HTTP opt-in), known after `listen`. */
  readonly url: string;
  readonly port: number;
}

export interface App {
  readonly server: HttpServer | HttpsServer;
  readonly service: Service;
  /** The recorded answers of fixtures mode, or null when it is off. */
  readonly fixtures: FixtureSet | null;
  /** Restores the state to the seed and clears everything a test changed (in-process twin of POST /admin/reset). */
  reset(): void;
  listen(): Promise<RunningApp>;
  /** Stops accepting connections, lets running requests finish for `graceMs`, then drops the rest. */
  close(graceMs?: number): Promise<void>;
}

function packageVersion(): string {
  const pkg = JSON.parse(readFileSync(join(packageDir, 'package.json'), 'utf8')) as { version: string };
  return pkg.version;
}

function readPem(label: string, file: string): Buffer {
  try {
    return readFileSync(file);
  } catch (e) {
    const reason = e instanceof Error && 'code' in e ? String(e.code) : 'unreadable';
    throw new Error(
      `cannot read the TLS ${label} ${file} (${reason}); generate the development PKI with "sh tools/mock-store/pki/gen.sh" ` +
        'or set MOCK_STORE_TLS_CERT and MOCK_STORE_TLS_KEY (MOCK_STORE_INSECURE_HTTP=1 opts in to plain HTTP for tests)',
    );
  }
}

/**
 * Checks the fixtures-mode certificate: an end-entity certificate whose names are EXACTLY the fixture host
 * names (DNS names only: no other name, no wildcard, no IP address). Anything else is refused at startup, so
 * fixtures mode can never present a certificate for a name it does not serve.
 */
export function checkFixturesCertificate(pem: Buffer, file: string): void {
  let cert: X509Certificate;
  try {
    cert = new X509Certificate(pem);
  } catch {
    throw new Error(`the fixtures certificate ${file} is not a PEM certificate`);
  }
  if (cert.ca) throw new Error(`the fixtures certificate ${file} is a CA certificate; give the server certificate`);
  const names = (cert.subjectAltName ?? '').split(',').map((n) => n.trim()).filter((n) => n !== '');
  const dns = names.filter((n) => n.startsWith('DNS:')).map((n) => n.slice(4).toLowerCase());
  const expected = [...FIXTURE_HOSTS].sort();
  if (dns.length !== names.length || JSON.stringify([...dns].sort()) !== JSON.stringify(expected)) {
    throw new Error(`the fixtures certificate ${file} must name exactly ${expected.join(', ')} (DNS names only), it names: ${names.join(', ') || 'nothing'}`);
  }
}

/**
 * Builds the service. Pass `port: 0` to bind an ephemeral port. Throws SeedError for a malformed seed.
 * It serves HTTPS (TLS 1.2 or newer, HTTP/1.1) when `tlsCertFile` and `tlsKeyFile` are given and plain HTTP
 * otherwise: unlike `main` (which defaults to the generated PKI), `createApp` defaults to plain HTTP so
 * in-process unit tests need no certificate. There is never a plain-HTTP listener beside the TLS one.
 */
export function createApp(options: AppOptions = {}): App {
  const { clock = systemClock, seed: givenSeed, log = () => {}, extraModules = [], ...overrides } = options;
  const defaults = configFromEnv({ MOCK_STORE_INSECURE_HTTP: '1' });
  const config: Config = { ...defaults, ...stripUndefined(overrides) };
  const seed = givenSeed ?? loadSeed(config.seedDir);
  const store = new Store(seed, clock);
  const content = config.contentSecret ? new ContentProtection(config.contentSecret) : ContentProtection.random();
  const service: Service = { store, config, content, version: packageVersion() };

  const router = new Router();
  for (const module of [...routeModules, ...extraModules]) router.add(...module(service));

  const onRequest = (req: IncomingMessage, res: ServerResponse): void => {
    void handle(req, res);
  };
  const { tlsCertFile: certFile, tlsKeyFile: keyFile } = config;
  if ((certFile === null) !== (keyFile === null)) {
    throw new Error('tlsCertFile and tlsKeyFile must be set together');
  }
  const tls = certFile !== null && keyFile !== null;
  // Fixtures mode: a second certificate, chosen by SNI for the fixture host names only.
  let fixtures: FixtureSet | null = null;
  let fixturesContext: SecureContext | null = null;
  if (config.fixtures !== null) {
    if (!tls) throw new Error('fixtures mode needs HTTPS (tlsCertFile and tlsKeyFile); it never serves plain HTTP');
    const cert = readPem('fixtures certificate', config.fixtures.certFile);
    checkFixturesCertificate(cert, config.fixtures.certFile);
    fixturesContext = createSecureContext({ cert, key: readPem('fixtures private key', config.fixtures.keyFile), minVersion: 'TLSv1.2' });
    fixtures = loadFixtures(config.fixtures.dir);
  }
  const server: HttpServer | HttpsServer = tls
    ? createSecureServer(
        {
          cert: readPem('certificate', certFile),
          key: readPem('private key', keyFile),
          minVersion: 'TLSv1.2',
          ALPNProtocols: ['http/1.1'],
          ...(fixturesContext !== null
            ? {
                SNICallback: (name: string, cb: (err: Error | null, ctx?: SecureContext) => void) =>
                  cb(null, isFixtureHost(name) ? (fixturesContext ?? undefined) : undefined),
              }
            : {}),
        },
        onRequest,
      )
    : createServer(onRequest);
  guardConnections(server, peerCheck(config.allowNetwork, log));
  // Slow-loris protection for a service that may sit on a shared CI host.
  server.requestTimeout = 30_000;
  server.headersTimeout = 10_000;

  async function handle(req: IncomingMessage, res: ServerResponse): Promise<void> {
    const started = process.hrtime.bigint();
    let pathname = '/';
    try {
      const url = new URL(req.url ?? '/', 'http://mock-store.invalid');
      pathname = url.pathname;
      if (fixtures !== null) {
        // The Host header and the TLS server name must agree whenever either is a fixture name, so a
        // connection made for one site can never be answered as another (RFC 9110 421).
        const host = (req.headers.host ?? '').toLowerCase().replace(/:\d+$/, '');
        const servername = (req.socket as TLSSocket).servername || '';
        if (isFixtureHost(host) || isFixtureHost(servername)) {
          pathname = `${host}${pathname}`;
          if (host !== servername.toLowerCase()) {
            throw new HttpError(421, 'misdirected-request', 'the Host header does not match the TLS server name');
          }
          serveFixture(fixtures, req, res, host);
          return;
        }
      }
      const { handler, params } = router.match(req.method ?? 'GET', pathname);
      await applyApiFaults(store, req, pathname);
      await handler({ req, res, url, params });
    } catch (e) {
      respondError(res, e);
    } finally {
      const ms = Number((process.hrtime.bigint() - started) / 1_000_000n);
      log(`${req.method ?? '?'} ${pathname} ${res.statusCode} ${ms}ms`);
    }
  }

  function respondError(res: ServerResponse, e: unknown): void {
    if (res.headersSent) {
      res.destroy();
      return;
    }
    if (e instanceof HttpError) {
      sendJson(res, e.status, errorBody(e.code, e.message), e.headers);
      return;
    }
    // Never echo internals to the client; the log line carries only the status.
    sendJson(res, 500, errorBody('internal-error', 'the mock store failed to handle the request'));
    log(`internal error: ${e instanceof Error ? e.name : typeof e}`);
  }

  return {
    server,
    service,
    fixtures,
    reset: () => store.reset(),
    listen: () =>
      new Promise((resolve, reject) => {
        server.once('error', reject);
        server.listen(config.port, config.host, () => {
          server.off('error', reject);
          const { port, address } = server.address() as AddressInfo;
          const host = address.includes(':') ? `[${address}]` : address;
          resolve({ url: `${tls ? 'https' : 'http'}://${host}:${port}`, port });
        });
      }),
    close: (graceMs = 2000) =>
      new Promise((resolve) => {
        if (!server.listening) {
          resolve();
          return;
        }
        const timer = setTimeout(() => server.closeAllConnections(), graceMs);
        server.close(() => {
          clearTimeout(timer);
          resolve();
        });
        server.closeIdleConnections();
      }),
  };
}

function stripUndefined<T extends object>(value: T): Partial<T> {
  return Object.fromEntries(Object.entries(value).filter(([, v]) => v !== undefined)) as Partial<T>;
}
