// Token refresh of the mock store plugin (REF-505), run in the SDK's MockHost with its clock and the recorded
// fixtures (refresh.json, account.json, library.json, details.json): no network. The entry points are the plugin's
// own (src/index.ts): getAccount sends one authorised request, getDetails of a signed-in user sends two at once
// (account and library) next to the public title request.
// Synthetic inline fixtures (not in the recorded files): a retry that is still 401, a 503 and a timeout on the
// refresh, an answer without tokens.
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

function inline(method: string, path: string, response: unknown, extra: Record<string, unknown> = {}): Fixture[] {
  return parseFixtureFile(JSON.stringify({ format: 1, fixtures: [{ request: { method, url: STORE + path, ...extra }, ...(response as object) }] }), 'inline');
}
const json = (status: number, body: unknown, headers: Record<string, string> = {}) => ({
  response: { status, headers: { 'content-type': 'application/json', ...headers }, body: { json: body } },
});
const bearer = (token: string) => ({ headers: { authorization: 'Bearer ' + token } });
const refreshForm = (token: string) => ({
  body: { form: [['grant_type', 'refresh_token'], ['refresh_token', token], ['client_id', 'org.golpo.mockstore']] },
});

interface Setup {
  /** Seeded secure storage; `expiresIn` is relative to the clock (negative: already expired); null leaves the key out. */
  access: string | null;
  refresh: string | null;
  expiresIn: number | null;
  extra?: Fixture[];
  fixtures?: Fixture[];
}

async function start(s: Setup) {
  const clock = new MockClock();
  const host = new MockHost({ manifest: MANIFEST, clock, fixtures: s.fixtures ?? [...recorded(), ...(s.extra ?? [])] });
  const seed: Record<string, string> = {};
  if (s.access !== null) seed[STORAGE_KEYS.accessToken] = s.access;
  if (s.refresh !== null) seed[STORAGE_KEYS.refreshToken] = s.refresh;
  if (s.expiresIn !== null) seed[STORAGE_KEYS.accessExpiresAt] = String(clock.now() + s.expiresIn);
  host.secureStorage!.seed(seed);
  const engine = await host.load(bundle, { entryPoints: ['getAccount', 'getDetails'] });
  open.push(engine);
  const requests = () => host.fetch!.requests.map((r) => `${r.method} ${r.url.replace(STORE, '')}`);
  const refreshes = () => host.fetch!.requests.filter((r) => r.url.endsWith('/oauth/token'));
  return { host, clock, engine, requests, refreshes };
}

async function fault(promise: Promise<unknown>): Promise<{ code?: string; reason?: string; message: string }> {
  const error = await promise.then(
    () => undefined,
    (e: unknown) => e,
  );
  expect(error).toBeInstanceOf(PluginFault);
  const t = (error as PluginFault).thrown as { code?: string; reason?: string; message?: string } | undefined;
  return { ...(t ?? {}), message: t?.message ?? (error as PluginFault).detail };
}

const ACCOUNT = { signedIn: true, displayName: 'Reader Seed', creditBalance: 3, ownedCount: 0 };
const ALL_KEYS = Object.values(STORAGE_KEYS);

describe('expired access token', () => {
  it('refreshes before the first request when the stored expiry has passed, then uses the new token', async () => {
    const t = await start({ access: 'access-refresh-ok', refresh: 'refresh-refresh-ok', expiresIn: -1 });
    expect(await t.engine.call('getAccount', [])).toEqual(ACCOUNT);
    expect(t.requests()).toEqual(['POST /oauth/token', 'GET /v1/account']);
    expect(t.host.secureStorage!.snapshot()).toMatchObject({
      [STORAGE_KEYS.accessToken]: 'access-refresh-ok-2',
      [STORAGE_KEYS.refreshToken]: 'refresh-refresh-ok-2',
    });
    expect(Number(t.host.secureStorage!.snapshot()[STORAGE_KEYS.accessExpiresAt])).toBe(t.clock.now() + 900_000);
  });

  it('refreshes when the token is within the skew of its expiry, and not before', async () => {
    const early = await start({ access: 'access-refresh-ok', refresh: 'refresh-refresh-ok', expiresIn: 29_000 });
    await early.engine.call('getAccount', []);
    expect(early.requests()[0]).toBe('POST /oauth/token');
    const fresh = await start({ access: 'access-refresh-ok-2', refresh: 'refresh-refresh-ok-2', expiresIn: 60_000 });
    await fresh.engine.call('getAccount', []);
    expect(fresh.requests()).toEqual(['GET /v1/account']);
  });

  it('follows the clock: a token that was good becomes expired when the clock moves', async () => {
    const t = await start({ access: 'access-refresh-ok-2', refresh: 'refresh-refresh-ok-2', expiresIn: 60_000 });
    await t.engine.call('getAccount', []);
    expect(t.refreshes()).toHaveLength(0);
    t.clock.advance(61_000);
    // The recorded fixtures know no refresh for the -2 family, so only the attempt is checked.
    await fault(t.engine.call('getAccount', [])).catch(() => undefined);
    expect(t.refreshes()).toHaveLength(1);
  });

  it('refreshes and retries once when the store answers 401 to a token that looked valid', async () => {
    const t = await start({ access: 'access-refresh-ok', refresh: 'refresh-refresh-ok', expiresIn: 600_000 });
    expect(await t.engine.call('getAccount', [])).toEqual(ACCOUNT);
    expect(t.requests()).toEqual(['GET /v1/account', 'POST /oauth/token', 'GET /v1/account']);
  });
});

describe('rotation safety', () => {
  it('stores the rotated refresh token before the new access token is used', async () => {
    const t = await start({ access: 'access-refresh-ok', refresh: 'refresh-refresh-ok', expiresIn: -1 });
    await t.engine.call('getAccount', []);
    const calls = t.host.calls;
    const rotated = calls.findIndex((c) => c.member === 'secureStorage.set' && c.args[1] === 'refresh-refresh-ok-2');
    const used = calls.findIndex((c) => c.member === 'fetch' && JSON.stringify(c.args[1]).includes('access-refresh-ok-2'));
    expect(rotated).toBeGreaterThanOrEqual(0);
    expect(used).toBeGreaterThan(rotated);
    const sets = calls.filter((c) => c.member === 'secureStorage.set').map((c) => c.args[0]);
    expect(sets).toEqual([STORAGE_KEYS.refreshToken, STORAGE_KEYS.accessToken, STORAGE_KEYS.accessExpiresAt]);
  });
});

describe('concurrent calls', () => {
  it('sends one refresh request for a burst that finds the token expired, and both requests succeed', async () => {
    const t = await start({ access: 'access-refresh-burst', refresh: 'refresh-refresh-burst', expiresIn: -1 });
    expect(await t.engine.call('getDetails', ['moby-dick'])).toMatchObject({ id: 'moby-dick', acquireMethods: ['credit'] });
    expect(t.refreshes()).toHaveLength(1);
    expect(t.requests().filter((r) => r.startsWith('GET')).sort()).toEqual(['GET /v1/account', 'GET /v1/library', 'GET /v1/titles/moby-dick?marketplace=us']);
  });

  it('sends one refresh request for a burst that is answered 401, and retries both requests once', async () => {
    const t = await start({ access: 'access-refresh-burst', refresh: 'refresh-refresh-burst', expiresIn: 600_000 });
    expect(await t.engine.call('getDetails', ['moby-dick'])).toMatchObject({ id: 'moby-dick', acquireMethods: ['credit'] });
    expect(t.refreshes()).toHaveLength(1);
    // The public title request, and the account and library requests twice each (401, then the retry).
    expect(t.requests().filter((r) => r.startsWith('GET') && !r.includes('/v1/titles'))).toHaveLength(4);
  });

  it('clears the in-flight promise when the refresh fails, so the next call tries again', async () => {
    const t = await start({
      access: 'access-refresh-ok',
      refresh: 'refresh-refresh-ok',
      expiresIn: -1,
      fixtures: [...inline('POST', '/oauth/token', { failure: { reason: 'timeout' } }, refreshForm('refresh-refresh-ok')), ...inline('GET', '/v1/account', json(200, ACCOUNT), bearer('access-x'))],
    });
    await fault(t.engine.call('getAccount', []));
    await fault(t.engine.call('getAccount', []));
    expect(t.refreshes()).toHaveLength(2);
  });
});

describe('revoked refresh token', () => {
  it('wipes the stored tokens and rejects with auth-required and no reason', async () => {
    const t = await start({ access: 'access-refresh-revoked', refresh: 'refresh-refresh-revoked', expiresIn: 600_000 });
    const f = await fault(t.engine.call('getAccount', []));
    expect(f.code).toBe('auth-required');
    expect(f.reason).toBeUndefined();
    expect(t.host.secureStorage!.snapshot()).toEqual({});
    expect(t.refreshes()).toHaveLength(1);
    // Signed out now: getAccount answers signedIn: false with no more requests at all.
    const before = t.requests().length;
    expect(await t.engine.call('getAccount', [])).toEqual({ signedIn: false });
    expect(t.requests()).toHaveLength(before);
  });

  it('names no token in the error message or in the logs', async () => {
    const logs: string[] = [];
    const t = await start({ access: 'access-refresh-revoked', refresh: 'refresh-refresh-revoked', expiresIn: -1 });
    const f = await fault(t.engine.call('getAccount', []));
    logs.push(f.message, JSON.stringify(t.host.log));
    expect(logs.join('\n')).not.toMatch(/access-refresh|refresh-refresh/);
  });
});

describe('failures that keep the tokens', () => {
  it('propagates a transport failure of the refresh as the host made it and wipes nothing', async () => {
    const t = await start({
      access: 'access-a',
      refresh: 'refresh-a',
      expiresIn: -1,
      fixtures: inline('POST', '/oauth/token', { failure: { reason: 'timeout' } }, refreshForm('refresh-a')),
    });
    const f = await fault(t.engine.call('getAccount', []));
    expect(f.code).toBe('network');
    expect(t.host.secureStorage!.snapshot()).toEqual({
      [STORAGE_KEYS.accessToken]: 'access-a',
      [STORAGE_KEYS.refreshToken]: 'refresh-a',
      [STORAGE_KEYS.accessExpiresAt]: String(t.clock.now() - 1),
    });
  });

  it('maps a 503 of the refresh to network (no reason: the host makes network reasons) and wipes nothing', async () => {
    const t = await start({
      access: 'access-a',
      refresh: 'refresh-a',
      expiresIn: -1,
      fixtures: inline('POST', '/oauth/token', json(503, { error: 'service-unavailable' }), refreshForm('refresh-a')),
    });
    const f = await fault(t.engine.call('getAccount', []));
    expect([f.code, f.reason]).toEqual(['network', undefined]);
    expect(Object.keys(t.host.secureStorage!.snapshot()).sort()).toEqual([...ALL_KEYS].sort());
  });
});

describe('auth-required', () => {
  it('sends no request at all when signed out (the token manager is never reached)', async () => {
    // getAccount itself answers signedIn: false when signed out; the token manager still refuses to send a request.
    const t = await start({ access: null, refresh: null, expiresIn: null });
    expect(await t.engine.call('getAccount', [])).toEqual({ signedIn: false });
    expect(t.requests()).toEqual([]);
  });

  it('is raised when the retry after a successful refresh is still answered 401', async () => {
    const t = await start({
      access: 'access-b',
      refresh: 'refresh-b',
      expiresIn: 600_000,
      fixtures: [
        ...inline('GET', '/v1/account', json(401, { error: 'invalid_token' }), bearer('access-b')),
        ...inline('POST', '/oauth/token', json(200, { access_token: 'access-b-2', token_type: 'Bearer', expires_in: 900, refresh_token: 'refresh-b-2' }), refreshForm('refresh-b')),
        ...inline('GET', '/v1/account', json(401, { error: 'invalid_token' }), bearer('access-b-2')),
      ],
    });
    const f = await fault(t.engine.call('getAccount', []));
    expect(f.code).toBe('auth-required');
    expect(t.requests()).toEqual(['GET /v1/account', 'POST /oauth/token', 'GET /v1/account']);
  });

  it('wipes and is auth-required when the refresh answer holds no tokens', async () => {
    const t = await start({
      access: 'access-c',
      refresh: 'refresh-c',
      expiresIn: -1,
      fixtures: inline('POST', '/oauth/token', json(200, { token_type: 'Bearer' }), refreshForm('refresh-c')),
    });
    expect((await fault(t.engine.call('getAccount', []))).code).toBe('auth-required');
    expect(t.host.secureStorage!.snapshot()).toEqual({});
  });
});
