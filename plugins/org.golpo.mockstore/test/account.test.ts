// getAccount of the mock store plugin (REF-506), run in the SDK's MockHost with the recorded fixtures: no network.
// Synthetic inline fixtures (not in the recorded files): 429 with Retry-After, 503, an answer that is not an account,
// an answer without displayName and ownedCount.
import { readdirSync, readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeAll, describe, expect, it } from 'vitest';
import { bundlePlugin, type Fixture, type HarnessEngine, MockClock, MockHost, parseFixtureFile, PluginFault } from '@golpoaudio/plugin-sdk';
import { STORAGE_KEYS } from '../src/keys.js';

const DIR = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const MANIFEST = JSON.parse(readFileSync(join(DIR, 'manifest.json'), 'utf8'));
const FIXTURES = join(DIR, 'fixtures');
const STORE = 'https://mock-store.golpo.test';

let bundle: string;
beforeAll(async () => {
  const built = await bundlePlugin({ projectDir: DIR, entry: join(DIR, 'src/index.ts') });
  expect(built.problems).toEqual([]);
  bundle = built.code ?? '';
});

const open: HarnessEngine[] = [];
afterEach(async () => {
  for (const engine of open.splice(0)) await engine.dispose();
});

const recorded = (): Fixture[] =>
  readdirSync(FIXTURES)
    .filter((f) => f.endsWith('.json'))
    .flatMap((f) => parseFixtureFile(readFileSync(join(FIXTURES, f), 'utf8'), f));

const account = (response: { status: number; headers?: Record<string, string>; body?: unknown }): Fixture[] =>
  parseFixtureFile(
    JSON.stringify({
      format: 1,
      fixtures: [
        {
          request: { method: 'GET', url: STORE + '/v1/account', headers: { authorization: 'Bearer access-x' } },
          response: { status: response.status, headers: { 'content-type': 'application/json', ...(response.headers ?? {}) }, body: { json: response.body ?? {} } },
        },
      ],
    }),
    'inline',
  );

async function start(tokens: { access: string; refresh: string } | null, fixtures: Fixture[] = recorded()) {
  const clock = new MockClock();
  const host = new MockHost({ manifest: MANIFEST, clock, fixtures });
  if (tokens !== null) {
    host.secureStorage!.seed({
      [STORAGE_KEYS.accessToken]: tokens.access,
      [STORAGE_KEYS.refreshToken]: tokens.refresh,
      [STORAGE_KEYS.accessExpiresAt]: String(clock.now() + 600_000),
    });
  }
  const engine = await host.load(bundle, { entryPoints: ['getAccount'] });
  open.push(engine);
  return { host, engine };
}

async function fault(promise: Promise<unknown>) {
  const error = await promise.then(
    () => undefined,
    (e: unknown) => e,
  );
  expect(error).toBeInstanceOf(PluginFault);
  const t = (error as PluginFault).thrown as { code?: string; reason?: string; message?: string; retryAfterSeconds?: number } | undefined;
  return { ...(t ?? {}), message: t?.message ?? (error as PluginFault).detail };
}

describe('getAccount', () => {
  it('answers signed out with no request and no throw when no tokens are stored', async () => {
    const t = await start(null);
    expect(await t.engine.call('getAccount', [])).toEqual({ signedIn: false });
    expect(t.host.fetch!.requests).toHaveLength(0);
  });

  it('reports the display name, balance and owned count from the store, with the bearer token', async () => {
    const t = await start({ access: 'access-refresh-ok-2', refresh: 'refresh-refresh-ok-2' });
    expect(await t.engine.call('getAccount', [])).toEqual({ signedIn: true, displayName: 'Reader Seed', creditBalance: 3, ownedCount: 0 });
    expect(t.host.fetch!.requests).toHaveLength(1);
    expect(t.host.fetch!.requests[0]!.url).toBe(STORE + '/v1/account');
  });

  it('omits fields the store did not send', async () => {
    const t = await start({ access: 'access-x', refresh: 'refresh-x' }, account({ status: 200, body: { credits: 0 } }));
    expect(await t.engine.call('getAccount', [])).toEqual({ signedIn: true, creditBalance: 0 });
  });

  it('maps 429 to rate-limited honouring Retry-After', async () => {
    const t = await start({ access: 'access-x', refresh: 'refresh-x' }, account({ status: 429, headers: { 'retry-after': '30' }, body: { error: 'rate-limited' } }));
    const f = await fault(t.engine.call('getAccount', []));
    expect(f.code).toBe('rate-limited');
    expect(f.retryAfterSeconds).toBe(30);
  });

  it('maps 503 to network with no reason', async () => {
    const t = await start({ access: 'access-x', refresh: 'refresh-x' }, account({ status: 503, body: { error: 'unavailable' } }));
    const f = await fault(t.engine.call('getAccount', []));
    expect([f.code, f.reason]).toEqual(['network', undefined]);
    expect(f.message).toContain('503');
  });

  it('maps an answer that is not an account to network with no reason', async () => {
    const t = await start({ access: 'access-x', refresh: 'refresh-x' }, account({ status: 200, body: { hello: 'world' } }));
    const f = await fault(t.engine.call('getAccount', []));
    expect([f.code, f.reason]).toEqual(['network', undefined]);
  });

  it('rejects with auth-required when the store no longer accepts the refresh token', async () => {
    const t = await start({ access: 'access-refresh-revoked', refresh: 'refresh-refresh-revoked' });
    expect((await fault(t.engine.call('getAccount', []))).code).toBe('auth-required');
    expect(t.host.secureStorage!.snapshot()).toEqual({});
  });
});
