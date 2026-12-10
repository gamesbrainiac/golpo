import { describe, expect, it } from 'vitest';
import { issueFamily, revokeFamily } from '../src/oauth/tokens.ts';
import type { MockState } from '../src/state/store.ts';
import { TOKEN, start } from './helpers.ts';

const CLIENT = 'org.golpo.mockstore';
const KEY = 'key-0123456789abcdef';
const JSON_TYPE = { 'content-type': 'application/json' };

interface PurchaseBody {
  id: string;
  titleId: string;
  method: string;
  credits: number;
  marketplace: string;
  status: string;
  purchasedAt: string;
  balance: number;
}

async function boot() {
  let now = 7_000_000;
  const lines: string[] = [];
  const { app, url } = await start({ clock: () => now, log: (l) => lines.push(l), controlToken: TOKEN });
  const state = (): MockState => app.service.store.state;
  const tokens: Record<string, string> = {};
  for (const name of ['reader', 'empty', 'other']) {
    const account = state().accounts.find((a) => a.username === name);
    if (!account) throw new Error(`no seeded user ${name}`);
    tokens[name] = issueFamily(state(), account.id, CLIENT, now).accessToken;
  }
  const raw = (user: string, body: string, headers: Record<string, string>) =>
    fetch(`${url}/v1/purchases`, {
      method: 'POST',
      body,
      headers: { authorization: `Bearer ${tokens[user]}`, ...headers },
    });
  const buy = (user: string, body: Record<string, unknown>, key: string | null = KEY, token: string | null = tokens[user] ?? null) =>
    fetch(`${url}/v1/purchases`, {
      method: 'POST',
      body: JSON.stringify(body),
      headers: {
        ...JSON_TYPE,
        ...(token ? { authorization: `Bearer ${token}` } : {}),
        ...(key === null ? {} : { 'idempotency-key': key }),
      },
    });
  const account = async (user: string) =>
    (await (await fetch(`${url}/v1/account`, { headers: { authorization: `Bearer ${tokens[user]}` } })).json()) as {
      displayName: string;
      credits: number;
      ownedCount: number;
    };
  /** Invariants after every scenario: no balance negative, balance = seed minus purchases, one purchase per title and account. */
  const invariant = () => {
    const seeded: Record<string, number> = { reader: 3, empty: 0, other: 3 };
    for (const a of state().accounts) {
      expect(Number.isInteger(a.credits)).toBe(true);
      expect(a.credits).toBeGreaterThanOrEqual(0);
      const mine = state().purchases.filter((p) => p.accountId === a.id);
      expect(a.credits).toBe((seeded[a.username] ?? 0) - mine.reduce((n, p) => n + p.credits, 0));
      expect(new Set(mine.map((p) => p.titleId)).size).toBe(mine.length);
      for (const p of mine) expect(p.method).toBe('credit');
    }
  };
  /** Credit-eligible titles on sale in `us`. */
  const eligible = () => state().titles.filter((x) => x.creditEligible && x.marketplaces.includes('us')).map((x) => x.id);
  /** A fresh sign-in for `user` at the current clock time (access tokens last 15 minutes). */
  const relogin = (user: string) => {
    const account = state().accounts.find((a) => a.username === user);
    tokens[user] = issueFamily(state(), account?.id ?? '', CLIENT, now).accessToken;
  };
  return { url, lines, relogin, state, tokens, buy, raw, account, invariant, eligible, tick: (ms: number) => (now += ms) };
}
type T = Awaited<ReturnType<typeof boot>>;

const json = async <B = { error: string }>(res: Response) => (await res.json()) as B;

describe('purchase scenarios from the spec', () => {
  it('Buy with a credit', async () => {
    const t = await boot();
    const res = await t.buy('reader', { titleId: 'dracula', method: 'credit' });
    expect(res.status).toBe(201);
    const body = await json<PurchaseBody>(res);
    expect(body).toMatchObject({ titleId: 'dracula', method: 'credit', credits: 1, marketplace: 'us', status: 'owned', balance: 2 });
    expect(body.id).toMatch(/^pur_[0-9a-f]{24}$/);
    expect(body.purchasedAt).toBe(new Date(7_000_000).toISOString());
    expect(await t.account('reader')).toEqual({ displayName: 'Reader Seed', credits: 2, ownedCount: 1 });
    t.invariant();
  });

  it('Insufficient credits', async () => {
    const t = await boot();
    const res = await t.buy('empty', { titleId: 'dracula', method: 'credit' });
    expect(res.status).toBe(402);
    expect((await json(res)).error).toBe('insufficient-credits');
    expect(await t.account('empty')).toMatchObject({ credits: 0, ownedCount: 0 });
    t.invariant();
  });

  it('Money method rejected', async () => {
    const t = await boot();
    for (const method of ['money', 'card', 'cash', 'CREDIT', 'Credit', ' credit', 'credits', '', 'paypal']) {
      const res = await t.buy('reader', { titleId: 'dracula', method });
      expect(res.status, method).toBe(400);
      expect((await json(res)).error, method).toBe('unsupported-method');
    }
    expect(await t.account('reader')).toMatchObject({ credits: 3, ownedCount: 0 });
    expect(t.state().purchases).toEqual([]);
    t.invariant();
  });

  it('Idempotent retry', async () => {
    const t = await boot();
    const first = await t.buy('reader', { titleId: 'dracula', method: 'credit' });
    const second = await t.buy('reader', { titleId: 'dracula', method: 'credit' });
    expect(first.status).toBe(201);
    expect(second.status).toBe(201);
    expect(second.headers.get('idempotent-replayed')).toBe('true');
    expect(first.headers.get('idempotent-replayed')).toBeNull();
    expect(await json(second)).toEqual(await json(first));
    expect(await t.account('reader')).toMatchObject({ credits: 2, ownedCount: 1 });
    t.invariant();
  });

  it('Already owned', async () => {
    const t = await boot();
    await t.buy('reader', { titleId: 'dracula', method: 'credit' }, 'first-key-0123456789');
    const res = await t.buy('reader', { titleId: 'dracula', method: 'credit' }, 'second-key-012345678');
    expect(res.status).toBe(409);
    expect((await json(res)).error).toBe('already-owned');
    expect(await t.account('reader')).toMatchObject({ credits: 2, ownedCount: 1 });
    t.invariant();
  });
});

describe('idempotency', () => {
  it('replays the original result however long after, even when the balance has moved on', async () => {
    const t = await boot();
    const first = await json<PurchaseBody>(await t.buy('reader', { titleId: 'dracula', method: 'credit' }));
    const second = t.eligible().find((id) => id !== 'dracula') ?? '';
    expect((await t.buy('reader', { titleId: second, method: 'credit' }, 'another-key-0123456')).status).toBe(201);
    t.tick(400 * 24 * 3600_000);
    t.relogin('reader');
    const again = await t.buy('reader', { titleId: 'dracula', method: 'credit' });
    expect(await json<PurchaseBody>(again)).toEqual(first);
    expect(first.balance).toBe(2);
    expect((await t.account('reader')).credits).toBe(1);
    t.invariant();
  });

  it('answers a replay many times with one charge', async () => {
    const t = await boot();
    for (let i = 0; i < 6; i++) expect((await t.buy('reader', { titleId: 'dracula', method: 'credit' })).status).toBe(201);
    expect((await t.account('reader')).credits).toBe(2);
    expect(t.state().purchases).toHaveLength(1);
    t.invariant();
  });

  it('refuses the same key for a different title or marketplace, without charging', async () => {
    const t = await boot();
    await t.buy('reader', { titleId: 'dracula', method: 'credit' });
    const other = t.eligible().find((id) => id !== 'dracula') ?? '';
    for (const body of [
      { titleId: other, method: 'credit' },
      { titleId: 'dracula', method: 'credit', marketplace: 'uk' },
    ]) {
      const res = await t.buy('reader', body);
      expect(res.status).toBe(409);
      expect((await json(res)).error).toBe('idempotency-key-reused');
    }
    expect(await t.account('reader')).toMatchObject({ credits: 2, ownedCount: 1 });
    t.invariant();
  });

  it('scopes keys to the account: another account using the same key buys on its own', async () => {
    const t = await boot();
    const a = await json<PurchaseBody>(await t.buy('reader', { titleId: 'dracula', method: 'credit' }));
    const b = await json<PurchaseBody>(await t.buy('other', { titleId: 'dracula', method: 'credit' }));
    expect(b.id).not.toBe(a.id);
    expect(b.balance).toBe(2);
    expect(await t.account('other')).toMatchObject({ credits: 2, ownedCount: 1 });
    expect(await t.account('reader')).toMatchObject({ credits: 2, ownedCount: 1 });
    t.invariant();
  });

  it('charges once for parallel identical requests', async () => {
    const t = await boot();
    const results = await Promise.all(Array.from({ length: 20 }, () => t.buy('reader', { titleId: 'dracula', method: 'credit' })));
    expect(results.every((r) => r.status === 201)).toBe(true);
    const ids = new Set((await Promise.all(results.map((r) => json<PurchaseBody>(r)))).map((b) => b.id));
    expect(ids.size).toBe(1);
    expect(t.state().purchases).toHaveLength(1);
    expect((await t.account('reader')).credits).toBe(2);
    t.invariant();
  });

  it('charges once for parallel different keys on one title', async () => {
    const t = await boot();
    const same = await Promise.all(
      Array.from({ length: 10 }, (_, i) => t.buy('reader', { titleId: 'dracula', method: 'credit' }, `parallel-key-${i}-0123456`)),
    );
    expect(same.map((r) => r.status).sort()).toEqual([201, ...Array<number>(9).fill(409)]);
    expect((await t.account('reader')).credits).toBe(2);
    t.invariant();
  });

  it('never overdraws on parallel purchases of different titles', async () => {
    const t = await boot();
    const ids = t.eligible();
    expect(ids.length).toBeGreaterThan(5);
    const many = await Promise.all(ids.map((id, i) => t.buy('reader', { titleId: id, method: 'credit' }, `parallel-title-${i}-012345`)));
    expect(many.filter((r) => r.status === 201)).toHaveLength(3);
    expect(many.filter((r) => r.status === 402)).toHaveLength(ids.length - 3);
    expect((await t.account('reader')).credits).toBe(0);
    t.invariant();
  });
});

describe('validation', () => {
  const ok = { titleId: 'dracula', method: 'credit' };
  const add = (name: string, fn: (t: T) => Promise<Response>, status: number, code: string) =>
    it(name, async () => {
      const t = await boot();
      const res = await fn(t);
      expect(res.status).toBe(status);
      expect((await json(res)).error).toBe(code);
      expect(await t.account('reader')).toMatchObject({ credits: 3, ownedCount: 0 });
      expect(t.state().purchases).toEqual([]);
      t.invariant();
    });
  const rawJson = (t: T, body: string) => t.raw('reader', body, { ...JSON_TYPE, 'idempotency-key': KEY });
  add('needs a JSON content type', (t) => t.raw('reader', JSON.stringify(ok), { 'content-type': 'text/plain', 'idempotency-key': KEY }), 415, 'unsupported-media-type');
  add('refuses invalid JSON', (t) => rawJson(t, '{nope'), 400, 'invalid-json');
  add('refuses a non-object body', (t) => rawJson(t, '[]'), 400, 'invalid-json');
  add('refuses an oversized body', (t) => t.buy('reader', { ...ok, marketplace: 'x'.repeat(2000) }), 413, 'payload-too-large');
  add('refuses a repeated field, even when the last value is valid', (t) => rawJson(t, '{"titleId":"dracula","method":"money","method":"credit"}'), 400, 'duplicate-field');
  add('refuses a repeated field with spaces before the colon', (t) => rawJson(t, '{"method" : "credit", "method" : "credit", "titleId": "dracula"}'), 400, 'duplicate-field');
  add('does not mistake a string value for a repeated field', (t) => rawJson(t, '{"titleId":"dracula","method":"money","marketplace":"\\"method\\":"}'), 400, 'unsupported-method');
  add('refuses an unknown field', (t) => t.buy('reader', { ...ok, price: 0 }), 400, 'invalid-request');
  add('requires a method', (t) => t.buy('reader', { titleId: 'dracula' }), 400, 'invalid-request');
  add('requires a string method', (t) => t.buy('reader', { titleId: 'dracula', method: 1 }), 400, 'invalid-request');
  add('requires a title id', (t) => t.buy('reader', { method: 'credit' }), 400, 'invalid-request');
  add('refuses a title id of the wrong type', (t) => t.buy('reader', { titleId: ['dracula'], method: 'credit' }), 400, 'invalid-request');
  add('refuses a malformed title id', (t) => t.buy('reader', { titleId: '../etc', method: 'credit' }), 400, 'invalid-request');
  add('refuses a non-string marketplace', (t) => t.buy('reader', { ...ok, marketplace: 5 }), 400, 'invalid-request');
  add('refuses an unknown marketplace', (t) => t.buy('reader', { ...ok, marketplace: 'xx' }), 400, 'unknown-marketplace');
  add('requires the idempotency key', (t) => t.buy('reader', ok, null), 400, 'idempotency-key-required');
  add('refuses a short key', (t) => t.buy('reader', ok, 'short'), 400, 'invalid-idempotency-key');
  add('refuses a long key', (t) => t.buy('reader', ok, 'k'.repeat(129)), 400, 'invalid-idempotency-key');
  add('refuses a key with other characters', (t) => t.buy('reader', ok, 'key with spaces 12345'), 400, 'invalid-idempotency-key');
  add('refuses a repeated key header', (t) => t.raw('reader', JSON.stringify(ok), { ...JSON_TYPE, 'idempotency-key': `${KEY}, ${KEY}` }), 400, 'invalid-idempotency-key');
  add('answers 404 for an unknown title', (t) => t.buy('reader', { titleId: 'no-such-title', method: 'credit' }), 404, 'title-not-found');
  add('answers 404 for a title not on sale in the default marketplace', (t) => t.buy('reader', { titleId: 'the-picture-of-dorian-gray', method: 'credit' }), 404, 'title-not-available');
  add('answers 404 for a title only on sale in another marketplace', (t) => t.buy('reader', { titleId: 'moby-dick', method: 'credit', marketplace: 'uk' }), 404, 'title-not-available');
  add('refuses a title that is not credit-eligible', (t) => t.buy('reader', { titleId: 'a-christmas-carol', method: 'credit' }), 422, 'not-credit-eligible');

  it('accepts the key format bounds and a marketplace where the title is on sale', async () => {
    const t = await boot();
    expect((await t.buy('reader', ok, 'a'.repeat(16))).status).toBe(201);
    expect((await t.buy('reader', { titleId: 'moby-dick', method: 'credit' }, 'b'.repeat(128))).status).toBe(201);
    const uk = await t.buy('reader', { titleId: 'through-the-looking-glass', method: 'credit', marketplace: 'uk' }, 'c.~_-'.repeat(4));
    expect(uk.status).toBe(201);
    expect((await json<PurchaseBody>(uk)).marketplace).toBe('uk');
    t.invariant();
  });

  it('checks the method before looking at the title, so a money request never reaches the catalogue', async () => {
    const t = await boot();
    const res = await t.buy('reader', { titleId: 'no-such-title', method: 'money' });
    expect((await json(res)).error).toBe('unsupported-method');
  });

  it('refuses the fourth purchase of a three-credit account', async () => {
    const t = await boot();
    const ids = t.eligible();
    for (const [i, id] of ids.slice(0, 3).entries()) {
      expect((await t.buy('reader', { titleId: id, method: 'credit' }, `seq-key-${i}-0123456789`)).status).toBe(201);
    }
    const res = await t.buy('reader', { titleId: ids[3] ?? '', method: 'credit' }, 'seq-key-3-0123456789');
    expect(res.status).toBe(402);
    expect(await t.account('reader')).toMatchObject({ credits: 0, ownedCount: 3 });
    t.invariant();
  });
});

describe('authentication', () => {
  it('answers 401 in the wrapper format without a token, with a wrong token and after revocation', async () => {
    const t = await boot();
    const body = { titleId: 'dracula', method: 'credit' };
    const family = t.state().tokenFamilies.find((f) => f.accountId === t.state().accounts.find((a) => a.username === 'reader')?.id);
    const revoked = t.tokens['reader'] ?? '';
    if (family) revokeFamily(t.state(), family.id);
    for (const token of [null, 'nonsense-token', revoked]) {
      const res = await t.buy('reader', body, KEY, token);
      expect(res.status).toBe(401);
      expect(await res.json()).toEqual({ error: 'invalid_token', message: 'a valid access token is required' });
      expect(res.headers.get('www-authenticate')).toContain('Bearer realm="golpo-mock-store"');
    }
    expect(t.state().purchases).toEqual([]);
    t.invariant();
  });

  it('answers 401 for an expired token, before reading the body', async () => {
    const t = await boot();
    t.tick(16 * 60_000);
    const res = await t.buy('reader', { titleId: 'dracula', method: 'money' });
    expect(res.status).toBe(401);
    expect(t.state().purchases).toEqual([]);
    t.invariant();
  });
});

describe('account, reset and logs', () => {
  it('reflects changes live and leaves other accounts alone', async () => {
    const t = await boot();
    expect(await t.account('reader')).toEqual({ displayName: 'Reader Seed', credits: 3, ownedCount: 0 });
    await t.buy('reader', { titleId: 'dracula', method: 'credit' });
    expect(await t.account('reader')).toMatchObject({ credits: 2, ownedCount: 1 });
    expect(await t.account('other')).toMatchObject({ credits: 3, ownedCount: 0 });
    expect(await t.account('empty')).toMatchObject({ credits: 0, ownedCount: 0 });
    t.invariant();
  });

  it('reset restores the seeded balances and clears ownership and idempotency records', async () => {
    const t = await boot();
    await t.buy('reader', { titleId: 'dracula', method: 'credit' });
    const res = await fetch(`${t.url}/admin/reset`, { method: 'POST', headers: { 'x-control-token': TOKEN } });
    expect(res.status).toBe(200);
    expect(t.state().purchases).toEqual([]);
    const account = t.state().accounts.find((a) => a.username === 'reader');
    expect(account?.credits).toBe(3);
    // Reset also signs everyone out, so sign in again on the fresh state; the old key buys afresh.
    const token = issueFamily(t.state(), account?.id ?? '', CLIENT, 7_000_000).accessToken;
    const again = await t.buy('reader', { titleId: 'dracula', method: 'credit' }, KEY, token);
    expect(again.status).toBe(201);
    expect(again.headers.get('idempotent-replayed')).toBeNull();
    expect((await json<PurchaseBody>(again)).balance).toBe(2);
  });

  it('writes no token, key or request body to the log, and keeps the key out of the state in clear', async () => {
    const t = await boot();
    await t.buy('reader', { titleId: 'dracula', method: 'credit' }, 'secret-idem-key-0123456');
    await t.buy('reader', { titleId: 'dracula', method: 'money' }, 'secret-idem-key-0123456');
    const log = t.lines.join('\n');
    expect(log).toContain('POST /v1/purchases');
    expect(log).not.toContain('secret-idem-key');
    expect(log).not.toContain(t.tokens['reader'] ?? 'x');
    expect(log).not.toContain('money');
    expect(JSON.stringify(t.state().purchases)).not.toContain('secret-idem-key');
  });
});
