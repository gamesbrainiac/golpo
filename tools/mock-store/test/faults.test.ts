import { createHash } from 'node:crypto';
import { describe, expect, it } from 'vitest';
import { MAX_DELAY_MS, MAX_FAULT_TIMES, MAX_RETRY_AFTER_SECONDS } from '../src/faults.ts';
import { issueFamily } from '../src/oauth/tokens.ts';
import { TOKEN, start } from './helpers.ts';

const CLIENT = 'org.golpo.mockstore';
const SECRET = Buffer.from('b1'.repeat(32), 'hex');
const T0 = Date.parse('2026-03-01T10:00:00.000Z');
const JSON_TYPE = { 'content-type': 'application/json' };
const CONTROL = { 'x-control-token': TOKEN };
const sha256 = (b: Buffer): string => createHash('sha256').update(b).digest('hex');

interface LicenceFile {
  chapterIndex: number;
  url: string;
  sizeBytes: number;
  sha256: string;
}

async function boot(options: { controlToken?: string | null } = {}) {
  let now = T0;
  const lines: string[] = [];
  const { app, url } = await start({
    clock: () => now,
    log: (l) => lines.push(l),
    controlToken: options.controlToken === undefined ? TOKEN : options.controlToken,
    contentSecret: SECRET,
  });
  const state = () => app.service.store.state;
  const tokens: Record<string, string> = {};
  const refresh: Record<string, string> = {};
  const signIn = (user: string): void => {
    const account = state().accounts.find((a) => a.username === user);
    if (!account) throw new Error(`no seeded user ${user}`);
    const t = issueFamily(state(), account.id, CLIENT, now);
    tokens[user] = t.accessToken;
    refresh[user] = t.refreshToken;
  };
  for (const user of ['reader', 'empty', 'other']) signIn(user);
  const auth = (user: string): Record<string, string> => ({ authorization: `Bearer ${tokens[user]}` });
  const admin = (method: string, path: string, body?: unknown, headers: Record<string, string> = CONTROL) =>
    fetch(`${url}${path}`, {
      method,
      headers: { ...headers, ...(body === undefined ? {} : JSON_TYPE) },
      ...(body === undefined ? {} : { body: JSON.stringify(body) }),
    });
  const enable = async (body: Record<string, unknown>) => {
    const res = await admin('POST', '/admin/faults', body);
    expect(res.status).toBe(201);
    return (await res.json()) as Record<string, unknown>;
  };
  const account = (user: string) => fetch(`${url}/v1/account`, { headers: auth(user) });
  const purchase = (user: string, titleId = 'dracula', key = `key-${user}-${titleId}-0123456789`) =>
    fetch(`${url}/v1/purchases`, {
      method: 'POST',
      headers: { ...JSON_TYPE, ...auth(user), 'idempotency-key': key },
      body: JSON.stringify({ titleId, method: 'credit' }),
    });
  const credits = (user: string): number => state().accounts.find((a) => a.username === user)?.credits ?? -1;
  const licence = async (user: string, titleId = 'dracula') => {
    const res = await fetch(`${url}/v1/titles/${titleId}/licence`, { headers: auth(user) });
    expect(res.status).toBe(200);
    return (await res.json()) as { files: LicenceFile[] };
  };
  const refreshToken = (user: string) =>
    fetch(`${url}/oauth/token`, {
      method: 'POST',
      headers: { 'content-type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams({ grant_type: 'refresh_token', refresh_token: refresh[user] ?? '', client_id: CLIENT }),
    });
  return { app, url, lines, state, tokens, signIn, auth, admin, enable, account, purchase, credits, licence, refreshToken, tick: (ms: number) => (now += ms) };
}
type T = Awaited<ReturnType<typeof boot>>;

async function errorOf(res: Response): Promise<{ status: number; body: unknown; headers: Record<string, string> }> {
  const headers: Record<string, string> = {};
  for (const [k, v] of res.headers) if (k !== 'date') headers[k] = v;
  return { status: res.status, body: await res.json(), headers };
}

describe('admin interface protection', () => {
  const routes: [string, string, unknown?][] = [
    ['GET', '/admin/faults'],
    ['POST', '/admin/faults', { fault: 'rate-limit' }],
    ['DELETE', '/admin/faults'],
    ['POST', '/admin/reset'],
    ['POST', '/admin/config', { downloadUrlTtlSeconds: 60 }],
  ];

  it('answers 401 in one format without a token and with a wrong one, on every route', async () => {
    const t = await boot();
    const seen = new Set<string>();
    for (const [method, path, body] of routes) {
      for (const headers of [{}, { 'x-control-token': 'wrong' }, { 'x-control-token': `${TOKEN}x` }, { 'x-control-token': '' }]) {
        const res = await t.admin(method, path, body, headers);
        const { status, body: json, headers: h } = await errorOf(res);
        expect(status, `${method} ${path}`).toBe(401);
        expect(h['www-authenticate']).toBe('X-Control-Token');
        seen.add(JSON.stringify(json));
      }
    }
    expect(seen.size).toBe(1);
    expect(t.state().faults).toEqual([]);
  });

  it('never accepts the token in a query string or an Authorization header', async () => {
    const t = await boot();
    expect((await fetch(`${t.url}/admin/faults?x-control-token=${TOKEN}`)).status).toBe(401);
    expect((await fetch(`${t.url}/admin/faults?control_token=${TOKEN}`)).status).toBe(401);
    expect((await fetch(`${t.url}/admin/faults`, { headers: { authorization: `Bearer ${TOKEN}` } })).status).toBe(401);
  });

  it('is disabled entirely (403 admin-disabled) when no control token is configured', async () => {
    const t = await boot({ controlToken: null });
    for (const [method, path, body] of routes) {
      for (const headers of [{}, CONTROL]) {
        const res = await t.admin(method, path, body, headers);
        expect(res.status, `${method} ${path}`).toBe(403);
        expect(((await res.json()) as { error: string }).error).toBe('admin-disabled');
      }
    }
    expect(t.state().faults).toEqual([]);
  });

  it('logs no token, query string or fault parameters', async () => {
    const t = await boot();
    await t.enable({ fault: 'rate-limit', account: 'reader', retryAfterSeconds: 77 });
    await t.admin('GET', '/admin/faults?x-control-token=secret-in-query');
    await t.admin('DELETE', '/admin/faults?account=reader');
    const log = t.lines.join('\n');
    expect(log).not.toContain(TOKEN);
    expect(log).not.toContain('secret-in-query');
    expect(log).not.toContain('77');
    expect(log).toContain('POST /admin/faults 201');
  });
});

describe('setting, listing and clearing faults', () => {
  it('lists what is on, replaces a fault of the same kind and scope, and clears by scope and kind', async () => {
    const t = await boot();
    expect(await (await t.admin('GET', '/admin/faults')).json()).toEqual({ faults: [] });
    expect(await t.enable({ fault: 'rate-limit', account: 'reader', retryAfterSeconds: 5 })).toEqual({
      fault: 'rate-limit', account: 'reader', times: null, retryAfterSeconds: 5,
    });
    await t.enable({ fault: 'rate-limit', account: 'reader', retryAfterSeconds: 9, times: 3 });
    await t.enable({ fault: 'slow-response', delayMs: 20 });
    await t.enable({ fault: 'corrupt-file', account: 'u-other', chapter: 1 });
    const listed = (await (await t.admin('GET', '/admin/faults')).json()) as { faults: unknown[] };
    expect(listed.faults).toEqual([
      { fault: 'rate-limit', account: 'reader', times: 3, retryAfterSeconds: 9 },
      { fault: 'slow-response', account: null, times: null, delayMs: 20 },
      { fault: 'corrupt-file', account: 'other', times: null, chapter: 1 },
    ]);
    const clear = async (query: string) => ((await (await t.admin('DELETE', `/admin/faults${query}`)).json()) as { cleared: number }).cleared;
    expect(await clear('?global=true')).toBe(1);
    expect(await clear('?account=reader&fault=slow-response')).toBe(0);
    expect(await clear('?account=reader')).toBe(1);
    expect(await clear('')).toBe(1);
    expect(t.state().faults).toEqual([]);
  });

  it('clears every fault on reset', async () => {
    const t = await boot();
    for (const fault of ['expired-token', 'rate-limit', 'slow-response', 'corrupt-file', 'insufficient-credit']) await t.enable({ fault });
    expect(t.state().faults).toHaveLength(5);
    expect((await t.admin('POST', '/admin/reset')).status).toBe(200);
    expect(t.state().faults).toEqual([]);
  });

  it('rejects invalid names, scopes, parameters and bodies strictly and changes nothing', async () => {
    const t = await boot();
    const bad: unknown[] = [
      {},
      { fault: 'nope' },
      { fault: 42 },
      { fault: 'rate-limit', account: 'nobody' },
      { fault: 'rate-limit', account: 7 },
      { fault: 'rate-limit', extra: 1 },
      { fault: 'rate-limit', retryAfterSeconds: 0 },
      { fault: 'rate-limit', retryAfterSeconds: MAX_RETRY_AFTER_SECONDS + 1 },
      { fault: 'rate-limit', retryAfterSeconds: 1.5 },
      { fault: 'rate-limit', retryAfterSeconds: '30' },
      { fault: 'rate-limit', delayMs: 5 },
      { fault: 'slow-response', delayMs: 0 },
      { fault: 'slow-response', delayMs: MAX_DELAY_MS + 1 },
      { fault: 'slow-response', retryAfterSeconds: 5 },
      { fault: 'corrupt-file', chapter: -1 },
      { fault: 'expired-token', chapter: 0 },
      { fault: 'insufficient-credit', times: 0 },
      { fault: 'insufficient-credit', times: MAX_FAULT_TIMES + 1 },
      { fault: 'insufficient-credit', times: 'many' },
    ];
    for (const body of bad) {
      const res = await t.admin('POST', '/admin/faults', body);
      expect(res.status, JSON.stringify(body)).toBeGreaterThanOrEqual(400);
      expect(res.status, JSON.stringify(body)).toBeLessThan(500);
    }
    expect(t.state().faults).toEqual([]);
    const dup = await fetch(`${t.url}/admin/faults`, { method: 'POST', headers: { ...CONTROL, ...JSON_TYPE }, body: '{"fault":"rate-limit","fault":"corrupt-file"}' });
    expect(dup.status).toBe(400);
    const notJson = await fetch(`${t.url}/admin/faults`, { method: 'POST', headers: { ...CONTROL, 'content-type': 'text/plain' }, body: '{}' });
    expect(notJson.status).toBe(415);
    for (const query of ['?fault=nope', '?global=yes', '?global=true&account=reader', '?account=nobody', '?other=1']) {
      expect((await t.admin('DELETE', `/admin/faults${query}`)).status, query).toBeGreaterThanOrEqual(400);
    }
    expect((await t.admin('GET', '/admin/faults?x=1')).status).toBe(400);
  });
});

describe('expired-token', () => {
  it('refuses the account\'s existing tokens in the bearer wrapper\'s format while refresh still works', async () => {
    const t = await boot();
    const normal = await errorOf(await fetch(`${t.url}/v1/account`, { headers: { authorization: 'Bearer unknown-token-value' } }));
    await t.enable({ fault: 'expired-token', account: 'reader' });
    const faulted = await errorOf(await t.account('reader'));
    expect(faulted).toEqual(normal);
    expect(faulted.status).toBe(401);
    expect((await t.account('other')).status).toBe(200);
    // Refresh works and the new token is expired on arrival while the fault is on (expires_in 0).
    const res = await t.refreshToken('reader');
    expect(res.status).toBe(200);
    const body = (await res.json()) as { access_token: string; refresh_token: string; expires_in: number };
    expect(body.expires_in).toBe(0);
    expect((await fetch(`${t.url}/v1/account`, { headers: { authorization: `Bearer ${body.access_token}` } })).status).toBe(401);
    // Cleared: refreshing again yields a working token.
    await t.admin('DELETE', '/admin/faults?account=reader');
    const next = await fetch(`${t.url}/oauth/token`, {
      method: 'POST',
      headers: { 'content-type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams({ grant_type: 'refresh_token', refresh_token: body.refresh_token, client_id: CLIENT }),
    });
    const fresh = (await next.json()) as { access_token: string; expires_in: number };
    expect(fresh.expires_in).toBeGreaterThan(0);
    expect((await fetch(`${t.url}/v1/account`, { headers: { authorization: `Bearer ${fresh.access_token}` } })).status).toBe(200);
  });

  it('lets a plugin refresh and retry once a limited fault is used up', async () => {
    const t = await boot();
    await t.enable({ fault: 'expired-token', account: 'reader', times: 2 });
    expect((await t.account('reader')).status).toBe(401);
    expect((await t.account('reader')).status).toBe(401);
    expect((await t.account('reader')).status).toBe(200);
    expect(t.state().faults).toEqual([]);
  });

  it('applies globally to every account, and the account\'s own fault is not needed', async () => {
    const t = await boot();
    await t.enable({ fault: 'expired-token' });
    for (const user of ['reader', 'other', 'empty']) expect((await t.account(user)).status).toBe(401);
    await t.admin('DELETE', '/admin/faults?global=true');
    for (const user of ['reader', 'other', 'empty']) expect((await t.account(user)).status).toBe(200);
  });

  it('issues tokens that are expired on arrival while it is on', async () => {
    const t = await boot();
    await t.enable({ fault: 'expired-token', account: 'reader' });
    t.signIn('reader');
    expect((await t.account('reader')).status).toBe(401);
    await t.admin('DELETE', '/admin/faults');
    t.signIn('reader');
    expect((await t.account('reader')).status).toBe(200);
  });
});

describe('rate-limit', () => {
  it('answers 429 with Retry-After and the standard body on API routes for that account only, until cleared', async () => {
    const t = await boot();
    await t.enable({ fault: 'rate-limit', account: 'reader', retryAfterSeconds: 30 });
    for (const path of ['/v1/account', '/v1/library', '/v1/titles/dracula/licence']) {
      const res = await fetch(`${t.url}${path}`, { headers: t.auth('reader') });
      expect(res.status, path).toBe(429);
      expect(res.headers.get('retry-after')).toBe('30');
      expect(await res.json()).toEqual({ error: 'rate-limited', message: 'too many requests; retry later' });
      expect([...res.headers.keys()].filter((k) => k.startsWith('x-'))).toEqual([]);
    }
    const catalogue = await fetch(`${t.url}/v1/titles`, { headers: t.auth('reader') });
    expect(catalogue.status).toBe(429);
    expect((await t.account('other')).status).toBe(200);
    expect((await fetch(`${t.url}/v1/titles`)).status).toBe(200);
    // Not the sign-in, token, health or about endpoints.
    expect((await t.refreshToken('reader')).status).toBe(200);
    expect((await fetch(`${t.url}/healthz`)).status).toBe(200);
    await t.admin('DELETE', '/admin/faults?account=reader');
    expect((await t.account('reader')).status).toBe(200);
  });

  it('defaults Retry-After to 1, counts down `times`, and a global fault hits everyone, even unauthenticated calls', async () => {
    const t = await boot();
    await t.enable({ fault: 'rate-limit', times: 2 });
    const first = await fetch(`${t.url}/v1/titles`);
    expect(first.status).toBe(429);
    expect(first.headers.get('retry-after')).toBe('1');
    expect((await t.account('other')).status).toBe(429);
    expect((await t.account('other')).status).toBe(200);
    expect(t.state().faults).toEqual([]);
  });

  it('prefers the account\'s own fault over the global one of the same kind', async () => {
    const t = await boot();
    await t.enable({ fault: 'rate-limit', retryAfterSeconds: 60, times: 1 });
    await t.enable({ fault: 'rate-limit', account: 'reader', retryAfterSeconds: 7 });
    expect((await t.account('reader')).headers.get('retry-after')).toBe('7');
    expect(t.state().faults.some((f) => f.accountId === null && f.remaining === 1)).toBe(true);
    expect((await t.account('other')).headers.get('retry-after')).toBe('60');
  });

  it('changes no state on a faulted purchase: no charge, no ownership, key still unused', async () => {
    const t = await boot();
    await t.enable({ fault: 'rate-limit', account: 'reader', times: 1 });
    expect((await t.purchase('reader')).status).toBe(429);
    expect(t.credits('reader')).toBe(3);
    expect(t.state().purchases).toEqual([]);
    const ok = await t.purchase('reader');
    expect(ok.status).toBe(201);
    expect(t.credits('reader')).toBe(2);
  });

  it('is applied after authentication: a bad token still gets 401 under a per-account fault', async () => {
    const t = await boot();
    await t.enable({ fault: 'rate-limit', account: 'reader' });
    expect((await fetch(`${t.url}/v1/account`, { headers: { authorization: 'Bearer nonsense' } })).status).toBe(401);
    expect((await fetch(`${t.url}/v1/account`)).status).toBe(401);
  });
});

describe('slow-response', () => {
  it('delays only the faulted account, does not block other requests, and then answers normally', async () => {
    const t = await boot();
    await t.enable({ fault: 'slow-response', account: 'reader', delayMs: 400 });
    const started = Date.now();
    const slow = t.account('reader').then((r) => ({ status: r.status, at: Date.now() - started }));
    const fast = await t.account('other');
    const fastAt = Date.now() - started;
    expect(fast.status).toBe(200);
    expect(fastAt).toBeLessThan(300);
    const done = await slow;
    expect(done.status).toBe(200);
    expect(done.at).toBeGreaterThanOrEqual(380);
  });

  it('applies globally, counts `times`, and still lets a 429 follow', async () => {
    const t = await boot();
    await t.enable({ fault: 'slow-response', delayMs: 120, times: 1 });
    await t.enable({ fault: 'rate-limit', account: 'reader' });
    const started = Date.now();
    const res = await t.account('reader');
    expect(Date.now() - started).toBeGreaterThanOrEqual(110);
    expect(res.status).toBe(429);
    expect(t.state().faults.map((f) => f.kind)).toEqual(['rate-limit']);
    const again = Date.now();
    await t.account('other');
    expect(Date.now() - again).toBeLessThan(100);
  });

  it('is bounded at twenty seconds, beyond the timeout of the app, and defaults to a short delay', async () => {
    const t = await boot();
    expect(MAX_DELAY_MS).toBe(20_000);
    expect((await t.admin('POST', '/admin/faults', { fault: 'slow-response', delayMs: 20_001 })).status).toBe(400);
    expect(await t.enable({ fault: 'slow-response', delayMs: 20_000 })).toMatchObject({ delayMs: 20_000 });
    expect(await t.enable({ fault: 'slow-response', account: 'reader' })).toMatchObject({ delayMs: 100 });
  });
});

describe('corrupt-file', () => {
  const sizeAndHeaders = (res: Response) => ({
    status: res.status,
    length: res.headers.get('content-length'),
    etag: res.headers.get('etag'),
    type: res.headers.get('content-type'),
    ranges: res.headers.get('accept-ranges'),
    cache: res.headers.get('cache-control'),
  });

  async function owner(t: T, user: string, titleId = 'dracula') {
    expect((await t.purchase(user, titleId)).status).toBe(201);
    return (await t.licence(user, titleId)).files;
  }

  it('serves bytes that miss the licence digest with identical length and headers, for that account only', async () => {
    const t = await boot();
    const mine = await owner(t, 'reader');
    const theirs = await owner(t, 'other');
    const good = await fetch(`${t.url}${mine[0]?.url ?? ''}`);
    const goodBytes = Buffer.from(await good.arrayBuffer());
    expect(sha256(goodBytes)).toBe(mine[0]?.sha256);
    await t.enable({ fault: 'corrupt-file', account: 'reader' });
    const bad = await fetch(`${t.url}${mine[0]?.url ?? ''}`);
    const badBytes = Buffer.from(await bad.arrayBuffer());
    expect(sizeAndHeaders(bad)).toEqual(sizeAndHeaders(good));
    expect(badBytes.length).toBe(goodBytes.length);
    expect(sha256(badBytes)).not.toBe(mine[0]?.sha256);
    // Documented positions: the first and the last byte are inverted.
    const differing = [...goodBytes.keys()].filter((i) => goodBytes[i] !== badBytes[i]);
    expect(differing).toEqual([0, goodBytes.length - 1]);
    expect(badBytes[0]).toBe((goodBytes[0] as number) ^ 0xff);
    // The other account's file is fine.
    const other = Buffer.from(await (await fetch(`${t.url}${theirs[0]?.url ?? ''}`)).arrayBuffer());
    expect(sha256(other)).toBe(theirs[0]?.sha256);
    // The licence itself is unchanged: the digest is the true one.
    expect((await t.licence('reader')).files[0]?.sha256).toBe(mine[0]?.sha256);
  });

  it('keeps range responses self-consistent with the corrupt whole file', async () => {
    const t = await boot();
    const files = await owner(t, 'reader');
    const file = files[0] as LicenceFile;
    await t.enable({ fault: 'corrupt-file', account: 'reader' });
    const whole = Buffer.from(await (await fetch(`${t.url}${file.url}`)).arrayBuffer());
    const size = whole.length;
    for (const [start, end] of [[0, 9], [5, 100], [size - 20, size - 1], [size - 1, size - 1], [100, 200], [0, size - 1]] as const) {
      const res = await fetch(`${t.url}${file.url}`, { headers: { range: `bytes=${start}-${end}` } });
      expect(res.status).toBe(206);
      expect(res.headers.get('content-range')).toBe(`bytes ${start}-${end}/${size}`);
      expect(Buffer.from(await res.arrayBuffer()).equals(whole.subarray(start, end + 1)), `${start}-${end}`).toBe(true);
    }
    const suffix = await fetch(`${t.url}${file.url}`, { headers: { range: 'bytes=-8' } });
    expect(Buffer.from(await suffix.arrayBuffer()).equals(whole.subarray(size - 8))).toBe(true);
  });

  it('can be limited to one chapter, to N downloads, and applies globally', async () => {
    const t = await boot();
    const title = t.state().titles.find((x) => x.creditEligible && x.marketplaces.includes('us') && x.chapters.length > 1);
    if (!title) throw new Error('no multi-chapter title');
    const files = await owner(t, 'reader', title.id);
    const digestOk = async (f: LicenceFile): Promise<boolean> =>
      sha256(Buffer.from(await (await fetch(`${t.url}${f.url}`)).arrayBuffer())) === f.sha256;
    await t.enable({ fault: 'corrupt-file', account: 'reader', chapter: 1 });
    expect(await digestOk(files[0] as LicenceFile)).toBe(true);
    expect(await digestOk(files[1] as LicenceFile)).toBe(false);
    await t.admin('DELETE', '/admin/faults');
    await t.enable({ fault: 'corrupt-file', times: 2 });
    expect(await digestOk(files[0] as LicenceFile)).toBe(false);
    // HEAD does not use a triggering.
    expect((await fetch(`${t.url}${files[0]?.url ?? ''}`, { method: 'HEAD' })).status).toBe(200);
    expect(await digestOk(files[1] as LicenceFile)).toBe(false);
    expect(await digestOk(files[0] as LicenceFile)).toBe(true);
    expect(t.state().faults).toEqual([]);
  });

  it('lets a global fault apply when the account\'s own chapter filter does not match', async () => {
    const t = await boot();
    const title = t.state().titles.find((x) => x.creditEligible && x.marketplaces.includes('us') && x.chapters.length > 1);
    const files = await owner(t, 'reader', title?.id);
    await t.enable({ fault: 'corrupt-file', account: 'reader', chapter: 1 });
    await t.enable({ fault: 'corrupt-file' });
    const body = Buffer.from(await (await fetch(`${t.url}${files[0]?.url ?? ''}`)).arrayBuffer());
    expect(sha256(body)).not.toBe(files[0]?.sha256);
  });
});

describe('insufficient-credit', () => {
  it('refuses a purchase exactly like a real shortage and leaves balance and records untouched', async () => {
    const t = await boot();
    const real = await errorOf(await t.purchase('empty'));
    expect(real.status).toBe(402);
    await t.enable({ fault: 'insufficient-credit', account: 'reader' });
    const faulted = await errorOf(await t.purchase('reader'));
    expect(faulted).toEqual(real);
    expect(t.credits('reader')).toBe(3);
    expect(t.state().purchases).toEqual([]);
    expect((await (await t.account('reader')).json()) as { credits: number }).toMatchObject({ credits: 3, ownedCount: 0 });
    // Other accounts buy normally; a different kind of failure still wins over the fault.
    expect((await t.purchase('other')).status).toBe(201);
    const unknown = await t.purchase('reader', 'no-such-title');
    expect(unknown.status).toBe(404);
    await t.admin('DELETE', '/admin/faults?account=reader');
    expect((await t.purchase('reader')).status).toBe(201);
    expect(t.credits('reader')).toBe(2);
  });

  it('keeps idempotency: a replay of an earlier success returns the original result, and a faulted key is reusable', async () => {
    const t = await boot();
    const first = await t.purchase('reader', 'dracula', 'replay-key-0123456789');
    const original = await first.json();
    await t.enable({ fault: 'insufficient-credit' });
    const replay = await t.purchase('reader', 'dracula', 'replay-key-0123456789');
    expect(replay.status).toBe(201);
    expect(replay.headers.get('idempotent-replayed')).toBe('true');
    expect(await replay.json()).toEqual(original);
    // Already owned is reported as normal, before the fault.
    expect((await t.purchase('reader', 'dracula', 'another-key-0123456789')).status).toBe(409);
    // A key refused by the fault was never recorded: it works once the fault is gone.
    const second = t.state().titles.find((x) => x.creditEligible && x.id !== 'dracula' && x.marketplaces.includes('us'));
    expect((await t.purchase('reader', second?.id, 'fault-key-0123456789')).status).toBe(402);
    await t.admin('DELETE', '/admin/faults');
    expect((await t.purchase('reader', second?.id, 'fault-key-0123456789')).status).toBe(201);
  });

  it('counts only triggerings that made a difference, honours `times`, and ignores accounts already out of credits', async () => {
    const t = await boot();
    await t.enable({ fault: 'insufficient-credit', times: 1 });
    expect((await t.purchase('empty')).status).toBe(402);
    expect(t.state().faults).toHaveLength(1);
    expect((await t.purchase('reader')).status).toBe(402);
    expect(t.state().faults).toEqual([]);
    expect((await t.purchase('reader')).status).toBe(201);
  });
});

describe('several faults together', () => {
  it('keeps the existing log scrubbing intact with faults active', async () => {
    const t = await boot();
    for (const f of [{ fault: 'rate-limit', retryAfterSeconds: 3 }, { fault: 'corrupt-file' }, { fault: 'insufficient-credit' }, { fault: 'slow-response', delayMs: 5 }]) {
      await t.enable({ ...f, account: 'reader' });
    }
    await t.account('reader');
    await t.purchase('reader');
    const log = t.lines.join('\n');
    for (const secret of [t.tokens['reader'] ?? '', SECRET.toString('hex'), TOKEN]) expect(log).not.toContain(secret);
    for (const line of t.lines.filter((l) => !l.startsWith('internal'))) expect(line).toMatch(/^[A-Z]+ \/[^\s?]* \d{3} \d+ms$/);
  });
});
