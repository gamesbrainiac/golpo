// acquire of the mock store plugin (REF-509), run in the SDK's MockHost with the recorded fixtures: no network.
// Recorded fixtures: purchase.json and library.json (sessions buy, insufficient, retry, already-owned; the retry's
// first purchase answer is the recorder's synthetic timeout). Synthetic inline fixtures (not in the recorded files):
// a 503 and a 429 on the purchase, a 401 on the purchase followed by a refresh, a 409 already-owned race, a UK
// marketplace purchase.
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
const PURCHASES = STORE + '/v1/purchases';
/** A confirmation token as the host makes it (22 base64url characters), as the recorder's CONFIRM(n). */
const T = (n: number) => `T${n}`.padEnd(22, 'A');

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

interface Entry {
  method?: string;
  path: string;
  bearer?: string;
  key?: string;
  form?: [string, string][];
  json?: unknown;
  status: number;
  headers?: Record<string, string>;
  body?: unknown;
}
const inline = (entries: Entry[]): Fixture[] =>
  parseFixtureFile(
    JSON.stringify({
      format: 1,
      fixtures: entries.map((e) => {
        const headers: Record<string, string> = {};
        if (e.bearer !== undefined) headers.authorization = 'Bearer ' + e.bearer;
        if (e.key !== undefined) headers['idempotency-key'] = e.key;
        const request: Record<string, unknown> = { method: e.method ?? 'GET', url: STORE + e.path };
        if (Object.keys(headers).length > 0) request.headers = headers;
        if (e.form !== undefined) request.body = { form: e.form };
        if (e.json !== undefined) request.body = { json: e.json };
        return { request, response: { status: e.status, headers: { 'content-type': 'application/json', ...(e.headers ?? {}) }, body: { json: e.body ?? {} } } };
      }),
    }),
    'inline',
  );

const session = (name: string) => ({ access: `access-${name}`, refresh: `refresh-${name}` });

async function start(opts: { tokens?: { access: string; refresh: string }; settings?: Record<string, string>; fixtures?: Fixture[] } = {}) {
  const clock = new MockClock();
  const logs: unknown[] = [];
  const host = new MockHost({ manifest: MANIFEST, clock, fixtures: opts.fixtures ?? recorded(), onLog: (e: unknown) => logs.push(e) });
  if (opts.tokens !== undefined) {
    host.secureStorage!.seed({
      [STORAGE_KEYS.accessToken]: opts.tokens.access,
      [STORAGE_KEYS.refreshToken]: opts.tokens.refresh,
      [STORAGE_KEYS.accessExpiresAt]: String(clock.now() + 600_000),
    });
  }
  if (opts.settings !== undefined) host.settings!.setValues(opts.settings);
  const engine = await host.load(bundle, { entryPoints: ['acquire'] });
  open.push(engine);
  const requests = () => host.fetch!.requests.map((r) => ({ method: r.method, url: r.url, headers: r.headers ?? {}, body: r.body }));
  const purchases = () => requests().filter((r) => r.method === 'POST' && r.url === PURCHASES);
  /** Neither the logs nor anything kept by the host holds `token`. */
  const assertTokenKept = (token: string) => {
    expect(JSON.stringify(logs)).not.toContain(token);
    expect(JSON.stringify(host.storage!.snapshot())).not.toContain(token);
  };
  return { host, engine, logs, requests, purchases, assertTokenKept };
}

async function fault(promise: Promise<unknown>) {
  const error = await promise.then(
    () => undefined,
    (e: unknown) => e,
  );
  expect(error).toBeInstanceOf(PluginFault);
  const t = (error as PluginFault).thrown as { code?: string; reason?: string; message?: string; retryAfterSeconds?: number } | undefined;
  return { code: t?.code, reason: t?.reason, retryAfterSeconds: t?.retryAfterSeconds, message: String(t?.message ?? (error as PluginFault).detail ?? ''), text: String(error) };
}
/** The error says nothing about any token. */
const tokenFree = (f: { message: string; text: string }, ...tokens: string[]) => {
  for (const t of tokens) {
    expect(f.message).not.toContain(t);
    expect(f.text).not.toContain(t);
  }
};

describe('acquire', () => {
  it('buy with a credit: checks ownership, sends one purchase keyed by the confirmation token, resolves owned', async () => {
    const t = await start({ tokens: session('buy') });
    expect(await t.engine.call('acquire', ['moby-dick', 'credit', { confirmationToken: T(1) }])).toEqual({ status: 'owned' });
    const sent = t.requests();
    expect(sent.map((r) => `${r.method} ${r.url}`)).toEqual([`GET ${STORE}/v1/library/moby-dick`, `POST ${PURCHASES}`]);
    expect(sent[1]!.headers['idempotency-key']).toBe(T(1));
    expect(JSON.parse(String(sent[1]!.body))).toEqual({ titleId: 'moby-dick', method: 'credit' });
    t.assertTokenKept(T(1));
  });

  it('a repeat with the same token resends the identical purchase, which the store replays without a second charge', async () => {
    const t = await start({ tokens: session('buy') });
    await t.engine.call('acquire', ['moby-dick', 'credit', { confirmationToken: T(1) }]);
    expect(await t.engine.call('acquire', ['moby-dick', 'credit', { confirmationToken: T(1) }])).toEqual({ status: 'owned' });
    const [first, again] = t.purchases();
    expect(t.purchases()).toHaveLength(2);
    expect(again).toEqual(first);
    // The recorded second answer is the store's replay of the first purchase: the same purchase, not a new charge.
    const replay = recorded().filter((f) => f.request.method === 'POST' && f.request.headers?.['idempotency-key'] === T(1));
    expect(replay.map((f) => f.response?.headers?.['idempotent-replayed'])).toEqual([undefined, 'true']);
    // A new confirmation for the now owned title checks ownership first and sends no purchase.
    expect(await t.engine.call('acquire', ['moby-dick', 'credit', { confirmationToken: T(5) }])).toEqual({ status: 'owned' });
    expect(t.purchases()).toHaveLength(2);
  });

  it('insufficient credits: not-entitled with the detail in the message, nothing owned', async () => {
    const t = await start({ tokens: session('insufficient') });
    const f = await fault(t.engine.call('acquire', ['moby-dick', 'credit', { confirmationToken: T(2) }]));
    expect([f.code, f.reason]).toEqual(['not-entitled', undefined]);
    expect(f.message).toMatch(/enough credits/);
    tokenFree(f, T(2), 'access-insufficient', 'refresh-insufficient');
    expect(t.purchases()).toHaveLength(1);
    t.assertTokenKept(T(2));
  });

  it('missing token: no, empty, non-string or malformed tokens reject with not-entitled and send no request', async () => {
    const t = await start({ tokens: session('buy') });
    const bad: unknown[][] = [
      ['moby-dick', 'credit'],
      ['moby-dick', 'credit', undefined],
      ['moby-dick', 'credit', null],
      ['moby-dick', 'credit', {}],
      ['moby-dick', 'credit', { confirmationToken: '' }],
      ['moby-dick', 'credit', { confirmationToken: 12345678901234567890 }],
      ['moby-dick', 'credit', { confirmationToken: ['T1AAAAAAAAAAAAAAAAAAAA'] }],
      ['moby-dick', 'credit', { confirmationToken: 'short' }],
      ['moby-dick', 'credit', { confirmationToken: 'T1AAAAAAAAAAAAAAAAAAAA\r\nx-evil: 1' }],
      ['moby-dick', 'credit', 'T1AAAAAAAAAAAAAAAAAAAA'],
    ];
    for (const args of bad) {
      const f = await fault(t.engine.call('acquire', args));
      expect([f.code, f.reason], JSON.stringify(args)).toEqual(['not-entitled', undefined]);
      expect(f.message).toMatch(/confirmation/);
      tokenFree(f, 'T1AAAAAAAAAAAAAAAAAAAA');
    }
    expect(t.requests()).toEqual([]);
  });

  it('a method other than credit rejects with not-entitled and sends no request, with or without a token', async () => {
    const t = await start({ tokens: session('buy') });
    for (const args of [['moby-dick', 'money'], ['moby-dick', 'money', { confirmationToken: T(9) }]]) {
      const f = await fault(t.engine.call('acquire', args));
      expect([f.code, f.reason]).toEqual(['not-entitled', undefined]);
      tokenFree(f, T(9));
    }
    expect(t.requests()).toEqual([]);
  });

  it('retry after a network failure: the first call rejects network after one purchase; the retry with a new token finds the title owned and sends no purchase', async () => {
    const t = await start({ tokens: session('retry') });
    const f = await fault(t.engine.call('acquire', ['moby-dick', 'credit', { confirmationToken: T(3) }]));
    expect(f.code).toBe('network');
    tokenFree(f, T(3));
    expect(t.purchases()).toHaveLength(1);
    expect(t.purchases()[0]!.headers['idempotency-key']).toBe(T(3));
    const before = t.requests().length;
    expect(await t.engine.call('acquire', ['moby-dick', 'credit', { confirmationToken: T(4) }])).toEqual({ status: 'owned' });
    expect(t.requests().slice(before).map((r) => `${r.method} ${r.url}`)).toEqual([`GET ${STORE}/v1/library/moby-dick`]);
    expect(t.purchases()).toHaveLength(1);
    t.assertTokenKept(T(3));
    t.assertTokenKept(T(4));
  });

  it('a 5xx on the purchase is an unknown outcome: network, no resend in the call, and the retry checks the library first', async () => {
    const fixtures = inline([
      { path: '/v1/library/moby-dick', bearer: 'a1', status: 403, body: { error: 'not-entitled' } },
      { path: '/v1/library/moby-dick', bearer: 'a1', status: 200, body: { titleId: 'moby-dick' } },
      { method: 'POST', path: '/v1/purchases', bearer: 'a1', key: T(3), status: 503, body: { error: 'service-unavailable' } },
    ]);
    const t = await start({ tokens: { access: 'a1', refresh: 'r1' }, fixtures });
    const f = await fault(t.engine.call('acquire', ['moby-dick', 'credit', { confirmationToken: T(3) }]));
    expect([f.code, f.reason]).toEqual(['network', undefined]);
    expect(f.message).toMatch(/unknown/);
    expect(t.purchases()).toHaveLength(1);
    expect(await t.engine.call('acquire', ['moby-dick', 'credit', { confirmationToken: T(4) }])).toEqual({ status: 'owned' });
    expect(t.purchases()).toHaveLength(1);
  });

  it('a 401 on the purchase goes through the single refresh and resends the identical request with the same key', async () => {
    const fixtures = inline([
      { path: '/v1/library/moby-dick', bearer: 'a1', status: 403, body: { error: 'not-entitled' } },
      { method: 'POST', path: '/v1/purchases', bearer: 'a1', key: T(1), status: 401, headers: { 'www-authenticate': 'Bearer error="invalid_token"' }, body: { error: 'invalid_token' } },
      { method: 'POST', path: '/oauth/token', form: [['grant_type', 'refresh_token'], ['refresh_token', 'r1'], ['client_id', 'org.golpo.mockstore']], status: 200, body: { access_token: 'a2', refresh_token: 'r2', expires_in: 900 } },
      { method: 'POST', path: '/v1/purchases', bearer: 'a2', key: T(1), json: { titleId: 'moby-dick', method: 'credit' }, status: 201, body: { status: 'owned', titleId: 'moby-dick' } },
    ]);
    const t = await start({ tokens: { access: 'a1', refresh: 'r1' }, fixtures });
    expect(await t.engine.call('acquire', ['moby-dick', 'credit', { confirmationToken: T(1) }])).toEqual({ status: 'owned' });
    const [first, second] = t.purchases();
    expect(t.purchases()).toHaveLength(2);
    expect(second!.headers['idempotency-key']).toBe(first!.headers['idempotency-key']);
    expect(second!.body).toBe(first!.body);
    expect([first!.headers.authorization, second!.headers.authorization]).toEqual(['Bearer a1', 'Bearer a2']);
  });

  it('already owned before the call: no purchase request, resolves owned', async () => {
    const t = await start({ tokens: session('already-owned') });
    expect(await t.engine.call('acquire', ['dracula', 'credit', { confirmationToken: T(8) }])).toEqual({ status: 'owned' });
    expect(t.purchases()).toEqual([]);
  });

  it('a title bought between the check and the purchase (409 already-owned) resolves owned', async () => {
    const fixtures = inline([
      { path: '/v1/library/moby-dick', bearer: 'a1', status: 403, body: { error: 'not-entitled' } },
      { method: 'POST', path: '/v1/purchases', bearer: 'a1', key: T(1), status: 409, body: { error: 'already-owned' } },
    ]);
    const t = await start({ tokens: { access: 'a1', refresh: 'r1' }, fixtures });
    expect(await t.engine.call('acquire', ['moby-dick', 'credit', { confirmationToken: T(1) }])).toEqual({ status: 'owned' });
  });

  it('a title that is not credit-eligible is not-entitled; an unknown title is not-entitled reason not-found with no purchase', async () => {
    const t = await start({ tokens: session('buy') });
    const ineligible = await fault(t.engine.call('acquire', ['a-christmas-carol', 'credit', { confirmationToken: T(7) }]));
    expect([ineligible.code, ineligible.reason]).toEqual(['not-entitled', undefined]);
    expect(t.purchases()).toHaveLength(1);
    const unknown = await fault(t.engine.call('acquire', ['no-such-title', 'credit', { confirmationToken: T(6) }]));
    expect([unknown.code, unknown.reason]).toEqual(['not-entitled', 'not-found']);
    expect(t.purchases()).toHaveLength(1);
    tokenFree(ineligible, T(7));
    tokenFree(unknown, T(6));
  });

  it('signed out: auth-required with no request', async () => {
    const t = await start();
    const f = await fault(t.engine.call('acquire', ['moby-dick', 'credit', { confirmationToken: T(1) }]));
    expect([f.code, f.reason]).toEqual(['auth-required', undefined]);
    tokenFree(f, T(1));
    expect(t.requests()).toEqual([]);
  });

  it('429 on the purchase is rate-limited with the retry hint', async () => {
    const fixtures = inline([
      { path: '/v1/library/moby-dick', bearer: 'a1', status: 403, body: { error: 'not-entitled' } },
      { method: 'POST', path: '/v1/purchases', bearer: 'a1', key: T(1), status: 429, headers: { 'retry-after': '30' }, body: { error: 'rate-limited' } },
    ]);
    const t = await start({ tokens: { access: 'a1', refresh: 'r1' }, fixtures });
    const f = await fault(t.engine.call('acquire', ['moby-dick', 'credit', { confirmationToken: T(1) }]));
    expect([f.code, f.retryAfterSeconds]).toEqual(['rate-limited', 30]);
    tokenFree(f, T(1));
  });

  it('a marketplace other than the store default is named in the purchase', async () => {
    const fixtures = inline([
      { path: '/v1/library/through-the-looking-glass', bearer: 'a1', status: 403, body: { error: 'not-entitled' } },
      { method: 'POST', path: '/v1/purchases', bearer: 'a1', key: T(1), json: { titleId: 'through-the-looking-glass', method: 'credit', marketplace: 'uk' }, status: 201, body: { status: 'owned' } },
    ]);
    const t = await start({ tokens: { access: 'a1', refresh: 'r1' }, settings: { marketplace: 'uk' }, fixtures });
    expect(await t.engine.call('acquire', ['through-the-looking-glass', 'credit', { confirmationToken: T(1) }])).toEqual({ status: 'owned' });
  });
});
