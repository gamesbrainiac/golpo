// Tests of the worked example, run in the SDK harness with its mock clock, secure storage and sign-in sheet. The
// plugin is bundled as `golpo-plugin build` does it, without writing a file, and the network is never used.
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeAll, describe, expect, it } from 'vitest';
import { type Fixture, type HarnessEngine, MockClock, MockHost, PluginFault, bundlePlugin, parseFixtureFile } from '@golpoaudio/plugin-sdk';

const DIR = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const MANIFEST = JSON.parse(readFileSync(join(DIR, 'manifest.json'), 'utf8')) as Record<string, unknown>;
const SHOP = 'https://shop.example.org';
const CALLBACK = 'golpo-plugin://callback/org.example.account';
const TOKEN = 'abcdefghijklmnopqrstuv'; // 22 base64url characters, as the host makes them

let bundle = '';
beforeAll(async () => {
  const built = await bundlePlugin({ projectDir: DIR, entry: join(DIR, 'src/index.ts') });
  expect(built.problems).toEqual([]);
  bundle = built.code ?? '';
});

const open: HarnessEngine[] = [];
afterEach(async () => {
  for (const engine of open.splice(0)) await engine.dispose();
});

type Answer = { status: number; headers?: Record<string, string>; json?: unknown } | { failure: string };

/** One recorded answer to a request; `request` adds what the request must carry (headers, body). */
function fixture(method: string, path: string, answer: Answer, request: Record<string, unknown> = {}): Fixture[] {
  const response = 'failure' in answer ? { failure: { reason: answer.failure } } : { response: { status: answer.status, headers: { 'content-type': 'application/json', ...answer.headers }, body: { json: answer.json ?? {} } } };
  return parseFixtureFile(JSON.stringify({ format: 1, fixtures: [{ request: { method, url: SHOP + path, ...request }, ...response }] }), 'inline');
}
const bearer = (token: string) => ({ headers: { authorization: `Bearer ${token}` } });
const tokens = (access: string, refresh: string) => ({ status: 200, json: { access_token: access, refresh_token: refresh, expires_in: 900 } });

interface Start {
  /** Secure storage at the start; `expiresIn` is in milliseconds from the mock clock (negative: already expired). */
  seed?: { access: string; refresh: string; expiresIn: number };
  fixtures?: Fixture[];
  /** The page the sign-in sheet shows, as a function of the start URL. Without it the sheet cannot be shown. */
  sheet?: (url: URL) => string;
}

async function start(s: Start = {}) {
  const clock = new MockClock();
  const sheets: URL[] = [];
  const host = new MockHost({
    manifest: MANIFEST,
    clock,
    fixtures: s.fixtures ?? [],
    ...(s.sheet === undefined
      ? {}
      : {
          openSignIn: (args: readonly unknown[]) => {
            const url = new URL((args[0] as { url: string }).url);
            sheets.push(url);
            return { callbackUrl: s.sheet?.(url), cookies: [] };
          },
        }),
  });
  if (s.seed !== undefined) {
    host.secureStorage?.seed({ access_token: s.seed.access, refresh_token: s.seed.refresh, access_expires_at: String(clock.now() + s.seed.expiresIn) });
  }
  const engine = await host.load(bundle, { entryPoints: ['signIn', 'signOut', 'getAccount', 'acquire'] });
  open.push(engine);
  const requests = () => (host.fetch?.requests ?? []).map((r) => `${r.method} ${r.url.replace(SHOP, '')}`);
  const stored = () => host.secureStorage?.snapshot() ?? {};
  return { host, clock, engine, sheets, requests, stored };
}

/** What a call threw: the plugin's own error, as the host sees it. */
async function thrown(call: Promise<unknown>) {
  const error = await call.then(
    () => undefined,
    (e: unknown) => e,
  );
  expect(error).toBeInstanceOf(PluginFault);
  return (error as PluginFault).thrown as { code: string; reason?: string; message: string };
}

const echo = (query: string) => (url: URL) => `${url.searchParams.get('redirect_uri')}?${query}&state=${encodeURIComponent(url.searchParams.get('state') ?? '')}`;
const ACCOUNT_OK = fixture('GET', '/v1/account', { status: 200, json: { name: 'Sample Reader', credits: 3, owned: 1 } });

describe('signIn', () => {
  it('opens the sheet with PKCE and the host callback address, exchanges the code and stores the tokens', async () => {
    const t = await start({ sheet: echo('code=the-code'), fixtures: fixture('POST', '/oauth/token', tokens('access-1', 'refresh-1')) });
    await t.engine.call('signIn', []);
    const query = Object.fromEntries(t.sheets[0]?.searchParams ?? []);
    expect(t.sheets[0]?.origin + t.sheets[0]?.pathname).toBe(`${SHOP}/oauth/authorize`);
    expect(query).toMatchObject({ response_type: 'code', redirect_uri: CALLBACK, code_challenge_method: 'S256' });
    const exchange = Object.fromEntries(new URLSearchParams(t.host.fetch?.requests[0]?.body as string));
    expect(exchange).toMatchObject({ grant_type: 'authorization_code', code: 'the-code', redirect_uri: CALLBACK });
    expect(createHash('sha256').update(exchange['code_verifier'] ?? '').digest('base64url')).toBe(query['code_challenge']);
    expect(t.stored()).toMatchObject({ access_token: 'access-1', refresh_token: 'refresh-1', access_expires_at: String(t.clock.now() + 900_000) });
  });

  it('fails without a request when the answer does not carry the state it sent', async () => {
    const t = await start({ sheet: () => `${CALLBACK}?code=stolen&state=other` });
    expect(await thrown(t.engine.call('signIn', []))).toMatchObject({ code: 'auth-required' });
    expect(t.requests()).toEqual([]);
    expect(t.stored()).toEqual({});
  });

  it('reports a refusal at the shop as auth-required with the reason cancelled', async () => {
    const t = await start({ sheet: echo('error=access_denied') });
    expect(await thrown(t.engine.call('signIn', []))).toMatchObject({ code: 'auth-required', reason: 'cancelled' });
  });

  it('lets a closed sheet through as the host made it', async () => {
    const t = await start();
    expect(await thrown(t.engine.call('signIn', []))).toMatchObject({ code: 'auth-required', reason: 'sign-in-unavailable' });
  });

  it('stores nothing when the shop rejects the code, and keeps the code out of the message', async () => {
    const t = await start({ sheet: echo('code=bad-code-77'), fixtures: fixture('POST', '/oauth/token', { status: 400, json: { error: 'invalid_grant' } }) });
    const error = await thrown(t.engine.call('signIn', []));
    expect(error.code).toBe('auth-required');
    expect(error.message).not.toContain('bad-code-77');
    expect(t.stored()).toEqual({});
  });
});

describe('getAccount', () => {
  it('answers signed out with no request when no refresh token is stored', async () => {
    const t = await start();
    expect(await t.engine.call('getAccount', [])).toEqual({ signedIn: false });
    expect(t.requests()).toEqual([]);
  });

  it('reports the name, the credits and the owned count', async () => {
    const t = await start({ seed: { access: 'a1', refresh: 'r1', expiresIn: 600_000 }, fixtures: ACCOUNT_OK });
    expect(await t.engine.call('getAccount', [])).toEqual({ signedIn: true, displayName: 'Sample Reader', creditBalance: 3, ownedCount: 1 });
    expect(t.requests()).toEqual(['GET /v1/account']);
  });

  it('reports 429 as rate-limited with the Retry-After seconds, and an unusable answer as network', async () => {
    const busy = await start({ seed: { access: 'a1', refresh: 'r1', expiresIn: 600_000 }, fixtures: fixture('GET', '/v1/account', { status: 429, headers: { 'retry-after': '30' } }) });
    expect(await thrown(busy.engine.call('getAccount', []))).toMatchObject({ code: 'rate-limited', retryAfterSeconds: 30 });
    const odd = await start({ seed: { access: 'a1', refresh: 'r1', expiresIn: 600_000 }, fixtures: fixture('GET', '/v1/account', { status: 200, json: { name: 'x' } }) });
    expect(await thrown(odd.engine.call('getAccount', []))).toMatchObject({ code: 'network' });
  });
});

describe('refresh and rotation', () => {
  const expired = { access: 'old-access', refresh: 'old-refresh', expiresIn: -1 };
  const refreshed = [...fixture('POST', '/oauth/token', tokens('new-access', 'new-refresh')), ...fixture('GET', '/v1/account', { status: 200, json: { name: 'Sample Reader', credits: 3 } }, bearer('new-access'))];

  it('refreshes once when the stored token has expired, then uses the new access token', async () => {
    const t = await start({ seed: expired, fixtures: refreshed });
    expect(await t.engine.call('getAccount', [])).toMatchObject({ signedIn: true, creditBalance: 3 });
    expect(t.requests()).toEqual(['POST /oauth/token', 'GET /v1/account']);
    expect(Object.fromEntries(new URLSearchParams(t.host.fetch?.requests[0]?.body as string))).toMatchObject({ grant_type: 'refresh_token', refresh_token: 'old-refresh' });
  });

  it('stores the rotated refresh token before the new access token is used', async () => {
    const t = await start({ seed: expired, fixtures: refreshed });
    await t.engine.call('getAccount', []);
    const calls = t.host.calls;
    const rotated = calls.findIndex((c) => c.member === 'secureStorage.set' && c.args[1] === 'new-refresh');
    const used = calls.findIndex((c) => c.member === 'fetch' && JSON.stringify(c.args[1]).includes('new-access'));
    expect(rotated).toBeGreaterThanOrEqual(0);
    expect(used).toBeGreaterThan(rotated);
    expect(t.stored()).toMatchObject({ access_token: 'new-access', refresh_token: 'new-refresh' });
  });

  it('does not refresh a token that has time left, and refreshes within 30 seconds of its end', async () => {
    const fresh = await start({ seed: { access: 'a1', refresh: 'r1', expiresIn: 60_000 }, fixtures: ACCOUNT_OK });
    await fresh.engine.call('getAccount', []);
    expect(fresh.requests()).toEqual(['GET /v1/account']);
    const dying = await start({ seed: { access: 'a1', refresh: 'r1', expiresIn: 29_000 }, fixtures: refreshed });
    await dying.engine.call('getAccount', []);
    expect(dying.requests()[0]).toBe('POST /oauth/token');
  });

  it('refreshes and sends the request again once when the shop answers 401 to a token that looked good', async () => {
    const fixtures = [...fixture('GET', '/v1/account', { status: 401 }, bearer('old-access')), ...refreshed];
    const t = await start({ seed: { ...expired, expiresIn: 600_000 }, fixtures });
    expect(await t.engine.call('getAccount', [])).toMatchObject({ signedIn: true });
    expect(t.requests()).toEqual(['GET /v1/account', 'POST /oauth/token', 'GET /v1/account']);
  });

  it('gives up with auth-required when the request is still 401 after the refresh', async () => {
    const fixtures = [...fixture('GET', '/v1/account', { status: 401 }), ...fixture('POST', '/oauth/token', tokens('new-access', 'new-refresh'))];
    const t = await start({ seed: { ...expired, expiresIn: 600_000 }, fixtures });
    expect(await thrown(t.engine.call('getAccount', []))).toMatchObject({ code: 'auth-required' });
    expect(t.requests()).toHaveLength(3);
  });

  it('wipes the tokens when the shop rejects the refresh token', async () => {
    const t = await start({ seed: expired, fixtures: fixture('POST', '/oauth/token', { status: 400, json: { error: 'invalid_grant' } }) });
    expect(await thrown(t.engine.call('getAccount', []))).toMatchObject({ code: 'auth-required' });
    expect(t.stored()).toEqual({});
    expect(await t.engine.call('getAccount', [])).toEqual({ signedIn: false });
  });

  it('keeps the tokens when the refresh fails in transport, and passes the failure through', async () => {
    const t = await start({ seed: expired, fixtures: fixture('POST', '/oauth/token', { failure: 'offline' }) });
    expect(await thrown(t.engine.call('getAccount', []))).toMatchObject({ code: 'network', reason: 'offline' });
    expect(t.stored()).toMatchObject({ access_token: 'old-access', refresh_token: 'old-refresh' });
  });
});

describe('acquire', () => {
  const live = { access: 'a1', refresh: 'r1', expiresIn: 600_000 };
  const purchase = (answer: Answer) => fixture('POST', '/v1/purchases', answer, { headers: { 'idempotency-key': TOKEN }, body: { json: { titleId: 'dune', method: 'credit' } } });
  const acquire = (t: Awaited<ReturnType<typeof start>>, token = TOKEN) => t.engine.call('acquire', ['dune', 'credit', { confirmationToken: token }]);

  it('sends one purchase request keyed with the confirmation token and returns owned', async () => {
    const t = await start({ seed: live, fixtures: purchase({ status: 201, json: { status: 'owned' } }) });
    expect(await acquire(t)).toEqual({ status: 'owned' });
    expect(t.requests()).toEqual(['POST /v1/purchases']);
    expect(t.host.fetch?.requests[0]?.headers['idempotency-key']).toBe(TOKEN);
  });

  it('returns pending for a purchase the shop has not finished, and owned for a title the account already has', async () => {
    expect(await acquire(await start({ seed: live, fixtures: purchase({ status: 202 }) }))).toEqual({ status: 'pending' });
    expect(await acquire(await start({ seed: live, fixtures: purchase({ status: 409, json: { error: 'already-owned' } }) }))).toEqual({ status: 'owned' });
  });

  it('charges nothing and sends nothing without a usable token or with another method', async () => {
    const t = await start({ seed: live });
    for (const token of ['', 'short', undefined]) {
      expect(await thrown(t.engine.call('acquire', ['dune', 'credit', { confirmationToken: token }]))).toMatchObject({ code: 'not-entitled' });
    }
    expect(await thrown(t.engine.call('acquire', ['dune', 'money', { confirmationToken: TOKEN }]))).toMatchObject({ code: 'not-entitled' });
    expect(t.requests()).toEqual([]);
  });

  it('answers a signed-out account with auth-required and no request', async () => {
    const t = await start();
    expect(await thrown(acquire(t))).toMatchObject({ code: 'auth-required' });
    expect(t.requests()).toEqual([]);
  });

  it('maps not enough credits to not-entitled and an unknown title to not-entitled with reason not-found', async () => {
    const poor = await start({ seed: live, fixtures: purchase({ status: 402, json: { error: 'insufficient-credits' } }) });
    expect(await thrown(acquire(poor))).toMatchObject({ code: 'not-entitled', message: expect.stringContaining('enough credits') });
    const missing = await start({ seed: live, fixtures: purchase({ status: 404 }) });
    expect(await thrown(acquire(missing))).toMatchObject({ code: 'not-entitled', reason: 'not-found' });
  });

  it('reports a 5xx as network after one request, because the outcome is unknown', async () => {
    const t = await start({ seed: live, fixtures: purchase({ status: 503 }) });
    expect(await thrown(acquire(t))).toMatchObject({ code: 'network' });
    expect(t.requests()).toEqual(['POST /v1/purchases']);
  });

  it('keeps the confirmation token out of every message', async () => {
    const t = await start({ seed: live, fixtures: purchase({ status: 402 }) });
    expect((await thrown(acquire(t))).message).not.toContain(TOKEN);
  });
});

describe('signOut', () => {
  it('removes every token it holds', async () => {
    const t = await start({ seed: { access: 'a1', refresh: 'r1', expiresIn: 600_000 } });
    await t.engine.call('signOut', []);
    expect(t.stored()).toEqual({});
    expect(await t.engine.call('getAccount', [])).toEqual({ signedIn: false });
  });
});
