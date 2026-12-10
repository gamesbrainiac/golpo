import { readFileSync } from 'node:fs';
import { createServer } from 'node:http';
import type { IncomingMessage, Server, ServerResponse } from 'node:http';
import type { AddressInfo } from 'node:net';
import { join } from 'node:path';
import { configFromEnv, packageDir } from './config.ts';
import type { Config } from './config.ts';
import { HttpError, errorBody } from './http/errors.ts';
import { sendJson } from './http/json.ts';
import { Router } from './http/router.ts';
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
  /** Base URL such as `http://127.0.0.1:41233`, known after `listen`. */
  readonly url: string;
  readonly port: number;
}

export interface App {
  readonly server: Server;
  readonly service: Service;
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

/** Builds the service. Pass `port: 0` to bind an ephemeral port. Throws SeedError for a malformed seed. */
export function createApp(options: AppOptions = {}): App {
  const { clock = systemClock, seed: givenSeed, log = () => {}, extraModules = [], ...overrides } = options;
  const defaults = configFromEnv({});
  const config: Config = { ...defaults, ...stripUndefined(overrides) };
  const seed = givenSeed ?? loadSeed(config.seedDir);
  const store = new Store(seed, clock);
  const service: Service = { store, config, version: packageVersion() };

  const router = new Router();
  for (const module of [...routeModules, ...extraModules]) router.add(...module(service));

  const server = createServer((req, res) => {
    void handle(req, res);
  });
  // Slow-loris protection for a service that may sit on a shared CI host.
  server.requestTimeout = 30_000;
  server.headersTimeout = 10_000;

  async function handle(req: IncomingMessage, res: ServerResponse): Promise<void> {
    const started = process.hrtime.bigint();
    let pathname = '/';
    try {
      const url = new URL(req.url ?? '/', 'http://mock-store.invalid');
      pathname = url.pathname;
      const { handler, params } = router.match(req.method ?? 'GET', pathname);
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
    reset: () => store.reset(),
    listen: () =>
      new Promise((resolve, reject) => {
        server.once('error', reject);
        server.listen(config.port, config.host, () => {
          server.off('error', reject);
          const { port, address } = server.address() as AddressInfo;
          const host = address.includes(':') ? `[${address}]` : address;
          resolve({ url: `http://${host}:${port}`, port });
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
