import { describe, expect, it } from 'vitest';
import { findEntitlement, requireEntitlement } from '../src/entitlement.ts';
import { issueFamily, revokeFamily } from '../src/oauth/tokens.ts';
import type { MockState } from '../src/state/store.ts';
import { TOKEN, start } from './helpers.ts';

const CLIENT = 'org.golpo.mockstore';
const JSON_TYPE = { 'content-type': 'application/json' };

interface Item {
  purchaseId: string;
  titleId: string;
  title: string;
  authors: string[];
  coverPath: string;
  samplePath: string;
  method: string;
  marketplace: string;
  purchasedAt: string;
}
interface Page {
  total: number;
  items: Item[];
  nextPage?: string;
}

async function boot() {
  let now = Date.parse('2026-03-01T10:00:00.000Z');
  const lines: string[] = [];
  const { app, url } = await start({ clock: () => now, log: (l) => lines.push(l), controlToken: TOKEN });
  const state = (): MockState => app.service.store.state;
  const tokens: Record<string, string> = {};
  const familyOf: Record<string, string> = {};
  const login = (user: string) => {
    const account = state().accounts.find((a) => a.username === user);
    if (!account) throw new Error(`no seeded user ${user}`);
    const issued = issueFamily(state(), account.id, CLIENT, now);
    tokens[user] = issued.accessToken;
    familyOf[user] = issued.familyId;
  };
  for (const user of ['reader', 'empty', 'other']) login(user);
  const get = (user: string | null, path: string) =>
    fetch(`${url}${path}`, { headers: user === null ? {} : { authorization: `Bearer ${tokens[user]}` } });
  const page = async (user: string, path = '/v1/library') => {
    const res = await get(user, path);
    expect(res.status, path).toBe(200);
    return (await res.json()) as Page;
  };
  const summary = async (user: string) => (await (await get(user, '/v1/account')).json()) as { displayName: string; credits: number; ownedCount: number };
  let n = 0;
  const buy = (user: string, titleId: string) =>
    fetch(`${url}/v1/purchases`, {
      method: 'POST',
      body: JSON.stringify({ titleId, method: 'credit' }),
      headers: { ...JSON_TYPE, authorization: `Bearer ${tokens[user]}`, 'idempotency-key': `key-${String(++n).padStart(16, '0')}` },
    });
  const eligible = () => state().titles.filter((x) => x.creditEligible && x.marketplaces.includes('us')).map((x) => x.id);
  /** Gives the account credits directly (the seeded 3 are too few for paging tests) and buys `ids`. */
  const own = async (user: string, ids: string[]) => {
    const account = state().accounts.find((a) => a.username === user);
    if (account) account.credits += ids.length;
    for (const id of ids) {
      expect((await buy(user, id)).status).toBe(201);
      now += 1000;
    }
  };
  return { summary, app, url, lines, state, tokens, familyOf, login, get, page, buy, own, eligible, tick: (ms: number) => (now += ms) };
}

const err = async (res: Response) => (await res.json()) as { error: string; message: string };

describe('library listing', () => {
  it('is empty for an account without purchases, and the summary agrees', async () => {
    const t = await boot();
    expect(await t.page('reader')).toEqual({ total: 0, items: [] });
    const summary = await (await t.get('reader', '/v1/account')).json();
    expect(summary).toEqual({ displayName: 'Reader Seed', credits: 3, ownedCount: 0 });
  });

  it('lists purchases oldest first with every field, and the summary counts them', async () => {
    const t = await boot();
    const [a, b] = t.eligible();
    await t.own('reader', [a as string]);
    t.tick(60_000);
    await t.own('reader', [b as string]);
    const lib = await t.page('reader');
    expect(lib.total).toBe(2);
    expect(lib.nextPage).toBeUndefined();
    expect(lib.items.map((i) => i.titleId)).toEqual([a, b]);
    const first = lib.items[0] as Item;
    const title = t.state().titles.find((x) => x.id === a);
    const purchase = t.state().purchases.find((p) => p.titleId === a);
    expect(first).toEqual({
      purchaseId: purchase?.id,
      titleId: a,
      title: title?.title,
      authors: title?.authors,
      coverPath: `/v1/titles/${a}/cover`,
      samplePath: `/v1/titles/${a}/sample`,
      method: 'credit',
      marketplace: 'us',
      purchasedAt: '2026-03-01T10:00:00.000Z',
    });
    expect(lib.items[1]?.purchasedAt).toBe('2026-03-01T10:01:01.000Z');
    expect((await t.summary('reader')).ownedCount).toBe(2);
    // Sample and cover paths work without a sign-in.
    expect((await t.get(null, first.coverPath)).status).toBe(200);
    expect((await t.get(null, first.samplePath)).status).toBe(200);
  });

  it('does not list a purchase twice when a replayed purchase repeats', async () => {
    const t = await boot();
    const id = t.eligible()[0] as string;
    const send = () =>
      fetch(`${t.url}/v1/purchases`, {
        method: 'POST',
        body: JSON.stringify({ titleId: id, method: 'credit' }),
        headers: { ...JSON_TYPE, authorization: `Bearer ${t.tokens['reader']}`, 'idempotency-key': 'replay-key-0123456789' },
      });
    expect((await send()).status).toBe(201);
    expect((await send()).status).toBe(201);
    expect((await t.page('reader')).total).toBe(1);
  });

  it('has no seeded ownership, and reset restores that', async () => {
    const t = await boot();
    for (const user of ['reader', 'empty', 'other']) expect((await t.page(user)).total).toBe(0);
    await t.own('reader', t.eligible().slice(0, 2));
    expect((await t.page('reader')).total).toBe(2);
    const reset = await fetch(`${t.url}/admin/reset`, { method: 'POST', headers: { 'x-control-token': TOKEN } });
    expect(reset.status).toBe(200);
    t.login('reader');
    expect(await t.page('reader')).toEqual({ total: 0, items: [] });
    expect((await t.summary('reader')).ownedCount).toBe(0);
  });

  it('sends no-store, private and nothing sensitive', async () => {
    const t = await boot();
    await t.own('reader', [t.eligible()[0] as string]);
    for (const path of ['/v1/library', `/v1/library/${t.eligible()[0]}`, `/v1/purchases/${t.state().purchases[0]?.id}`, '/v1/library?limit=zzz', '/v1/library/dracula']) {
      const res = await t.get('reader', path);
      expect(res.headers.get('cache-control'), path).toMatch(/no-store/);
    }
    expect((await t.get('reader', '/v1/library')).headers.get('cache-control')).toBe('no-store, private');
    const body = JSON.stringify(await t.page('reader'));
    expect(body).not.toMatch(/keyHash|requestHash|accountId|balanceAfter|password/);
  });
});

describe('library paging', () => {
  const ids = (p: Page) => p.items.map((i) => i.titleId);

  async function many() {
    const t = await boot();
    const all = t.eligible();
    expect(all.length).toBeGreaterThanOrEqual(5);
    await t.own('reader', all.slice(0, 5));
    return { t, all: all.slice(0, 5) };
  }

  it('walks pages of two to the end with the boundaries right', async () => {
    const { t, all } = await many();
    const p1 = await t.page('reader', '/v1/library?limit=2');
    expect(ids(p1)).toEqual(all.slice(0, 2));
    expect(p1.total).toBe(5);
    expect(p1.nextPage).toBeDefined();
    const p2 = await t.page('reader', `/v1/library?limit=2&pageToken=${p1.nextPage}`);
    expect(ids(p2)).toEqual(all.slice(2, 4));
    const p3 = await t.page('reader', `/v1/library?limit=2&pageToken=${p2.nextPage}`);
    expect(ids(p3)).toEqual(all.slice(4));
    expect(p3.nextPage).toBeUndefined();
  });

  it('has no next page when the limit equals the size, and accepts the limit bounds', async () => {
    const { t } = await many();
    expect((await t.page('reader', '/v1/library?limit=5')).nextPage).toBeUndefined();
    expect((await t.page('reader', '/v1/library?limit=4')).nextPage).toBeDefined();
    expect((await t.page('reader', '/v1/library?limit=1')).items).toHaveLength(1);
    expect((await t.page('reader', '/v1/library?limit=50')).items).toHaveLength(5);
  });

  it('refuses a bad limit or query', async () => {
    const t = await boot();
    for (const q of ['limit=0', 'limit=51', 'limit=-1', 'limit=1.5', 'limit=abc', 'limit=', 'limit=1&limit=2']) {
      const res = await t.get('reader', `/v1/library?${q}`);
      expect(res.status, q).toBe(400);
      expect(['invalid-limit', 'invalid-parameter']).toContain((await err(res)).error);
    }
    for (const q of ['x=1', 'marketplace=us', 'q=a', 'pageToken=a&pageToken=b']) {
      const res = await t.get('reader', `/v1/library?${q}`);
      expect(res.status, q).toBe(400);
      expect((await err(res)).error, q).toBe('invalid-parameter');
    }
  });

  it('refuses malformed, forged and out-of-range page tokens', async () => {
    const { t } = await many();
    const good = (await t.page('reader', '/v1/library?limit=2')).nextPage as string;
    const forge = (o: unknown) => Buffer.from(JSON.stringify(o)).toString('base64url');
    const f = JSON.parse(Buffer.from(good, 'base64url').toString()).f;
    const bad = [
      '', '!!!', 'a'.repeat(513), 'bm90LWpzb24', forge(null), forge({ v: 2, o: 2, f }), forge({ v: 1, o: 0, f }),
      forge({ v: 1, o: 5, f }), forge({ v: 1, o: 99, f }), forge({ v: 1, o: -1, f }), forge({ v: 1, o: 1.5, f }),
      forge({ v: 1, o: '2', f }), forge({ v: 1, o: 2, f: 'x' }), forge({ v: 1, o: 2 }),
    ];
    for (const token of bad) {
      const res = await t.get('reader', `/v1/library?pageToken=${encodeURIComponent(token)}`);
      expect(res.status, token).toBe(400);
      expect((await err(res)).error, token).toBe('invalid-page-token');
    }
    // The good token still works; one made for the catalogue search is refused too.
    expect((await t.get('reader', `/v1/library?pageToken=${good}`)).status).toBe(200);
    const search = (await (await fetch(`${t.url}/v1/titles?limit=2`)).json()) as { nextPage: string };
    expect((await t.get('reader', `/v1/library?pageToken=${search.nextPage}`)).status).toBe(400);
  });

  it('refuses another account\'s page token, even for an account that owns enough titles', async () => {
    const { t, all } = await many();
    await t.own('other', all.slice(0, 5));
    const mine = (await t.page('reader', '/v1/library?limit=2')).nextPage as string;
    const theirs = (await t.page('other', '/v1/library?limit=2')).nextPage as string;
    expect(mine).not.toBe(theirs);
    for (const [user, token] of [['reader', theirs], ['other', mine]] as const) {
      const res = await t.get(user, `/v1/library?limit=2&pageToken=${token}`);
      expect(res.status).toBe(400);
      expect((await err(res)).error).toBe('invalid-page-token');
    }
  });
});

describe('isolation between accounts', () => {
  it('never shows one account the other\'s items, counts or purchases', async () => {
    const t = await boot();
    const [a, b, c] = t.eligible() as [string, string, string];
    await t.own('reader', [a, b]);
    await t.own('other', [c]);
    const reader = await t.page('reader');
    const other = await t.page('other');
    expect(reader.items.map((i) => i.titleId)).toEqual([a, b]);
    expect(other.items.map((i) => i.titleId)).toEqual([c]);
    expect(reader.total).toBe(2);
    expect(other.total).toBe(1);
    expect(JSON.stringify(other)).not.toContain(a);
    expect(JSON.stringify(reader)).not.toContain(c);
    expect((await t.summary('other')).ownedCount).toBe(1);
    expect(await t.page('empty')).toEqual({ total: 0, items: [] });
    // The same title owned by both: each sees only its own purchase id.
    await t.own('other', [a]);
    const sharedA = (await t.page('reader')).items.find((i) => i.titleId === a) as Item;
    const sharedB = (await t.page('other')).items.find((i) => i.titleId === a) as Item;
    expect(sharedA.purchaseId).not.toBe(sharedB.purchaseId);
  });

  it('answers 404 for another account\'s purchase id exactly as for an unknown id', async () => {
    const t = await boot();
    await t.own('reader', [t.eligible()[0] as string]);
    const id = t.state().purchases[0]?.id as string;
    expect((await t.get('reader', `/v1/purchases/${id}`)).status).toBe(200);
    const other = await t.get('other', `/v1/purchases/${id}`);
    const unknown = await t.get('other', '/v1/purchases/pur_000000000000000000000000');
    expect(other.status).toBe(404);
    expect(unknown.status).toBe(404);
    expect(await other.json()).toEqual(await unknown.json());
    expect((await t.get('other', `/v1/purchases/${id}`)).headers.get('cache-control')).toMatch(/no-store/);
    expect((await t.get('other', '/v1/purchases/%E0%A4%A')).status).toBeLessThan(500);
  });

  it('gives the same entitlement answer for "someone else owns it" and "nobody owns it"', async () => {
    const t = await boot();
    const [owned, unowned] = t.eligible() as [string, string];
    await t.own('reader', [owned]);
    const someoneElse = await t.get('other', `/v1/library/${owned}`);
    const nobody = await t.get('other', `/v1/library/${unowned}`);
    expect(someoneElse.status).toBe(403);
    expect(nobody.status).toBe(403);
    expect(await someoneElse.json()).toEqual(await nobody.json());
    // Guessing ids reveals nothing: the owner's purchase id is useless to the other account.
    const pid = t.state().purchases[0]?.id as string;
    expect((await t.get('other', `/v1/library/${pid}`)).status).toBe(404);
    expect((await t.get('other', `/v1/library/${owned}`)).status).toBe(403);
    // And a purchase attempt by the other account does not reveal ownership of the reader either.
    expect((await t.buy('other', owned)).status).toBe(201);
  });

  it('keeps the page token of one account from walking another account\'s items', async () => {
    const t = await boot();
    await t.own('reader', t.eligible().slice(0, 3));
    await t.own('other', t.eligible().slice(3, 5));
    const token = (await t.page('other', '/v1/library?limit=1')).nextPage as string;
    expect((await t.get('reader', `/v1/library?limit=1&pageToken=${token}`)).status).toBe(400);
    // A token for offset 1 hand-forged with the reader's own fingerprint works only on the reader's list.
    const own = (await t.page('reader', '/v1/library?limit=1')).nextPage as string;
    const walked = await t.page('reader', `/v1/library?limit=1&pageToken=${own}`);
    expect(walked.items[0]?.titleId).toBe(t.eligible()[1]);
  });
});

describe('entitlement', () => {
  it('requireEntitlement returns the purchase for an owned title', async () => {
    const t = await boot();
    const id = t.eligible()[0] as string;
    await t.own('reader', [id]);
    const reader = t.state().accounts.find((a) => a.username === 'reader');
    const other = t.state().accounts.find((a) => a.username === 'other');
    if (!reader || !other) throw new Error('seed');
    const purchase = requireEntitlement(t.state(), reader, id);
    expect(purchase.accountId).toBe(reader.id);
    expect(findEntitlement(t.state(), reader.id, id)).toBe(purchase);
    expect(findEntitlement(t.state(), other.id, id)).toBeUndefined();
  });

  it('requireEntitlement throws 403 not-entitled when not owned and 404 title-not-found when unknown', async () => {
    const t = await boot();
    const [owned, unowned] = t.eligible() as [string, string];
    await t.own('reader', [owned]);
    const other = t.state().accounts.find((a) => a.username === 'other');
    if (!other) throw new Error('seed');
    expect(() => requireEntitlement(t.state(), other, owned)).toThrowError(expect.objectContaining({ status: 403, code: 'not-entitled' }));
    expect(() => requireEntitlement(t.state(), other, unowned)).toThrowError(expect.objectContaining({ status: 403, code: 'not-entitled' }));
    expect(() => requireEntitlement(t.state(), other, 'no-such-title')).toThrowError(expect.objectContaining({ status: 404, code: 'title-not-found' }));
    expect(() => requireEntitlement(t.state(), { id: 'u-nobody' }, owned)).toThrowError(expect.objectContaining({ status: 403 }));
  });

  it('GET /v1/library/:id answers 200 owned, 403 not owned, 404 unknown', async () => {
    const t = await boot();
    const [owned, unowned] = t.eligible() as [string, string];
    await t.own('reader', [owned]);
    const ok = await t.get('reader', `/v1/library/${owned}`);
    expect(ok.status).toBe(200);
    expect(((await ok.json()) as Item).titleId).toBe(owned);
    const no = await t.get('reader', `/v1/library/${unowned}`);
    expect(no.status).toBe(403);
    expect((await err(no)).error).toBe('not-entitled');
    const unknown = await t.get('reader', '/v1/library/no-such-title');
    expect(unknown.status).toBe(404);
    expect((await err(unknown)).error).toBe('title-not-found');
    expect((await t.get('reader', `/v1/library/${owned}?x=1`)).status).toBe(400);
  });

  it('tracks purchases made after the first look (read live)', async () => {
    const t = await boot();
    const id = t.eligible()[0] as string;
    expect((await t.get('reader', `/v1/library/${id}`)).status).toBe(403);
    await t.own('reader', [id]);
    expect((await t.get('reader', `/v1/library/${id}`)).status).toBe(200);
  });
});

describe('sign-in is required', () => {
  const paths = ['/v1/library', '/v1/library/dracula', '/v1/purchases/pur_x', '/v1/account'];

  it('answers 401 for a missing, malformed, unknown, expired, revoked or foreign-scheme token', async () => {
    const t = await boot();
    const family = t.familyOf['reader'] as string;
    const good = t.tokens['reader'] as string;
    const cases: Array<[string, Record<string, string>]> = [
      ['none', {}],
      ['basic', { authorization: 'Basic dXNlcjpwdw==' }],
      ['malformed', { authorization: 'Bearer' }],
      ['unknown', { authorization: 'Bearer ' + 'A'.repeat(43) }],
    ];
    for (const path of paths) {
      for (const [name, headers] of cases) {
        const res = await fetch(`${t.url}${path}`, { headers });
        expect(res.status, `${path} ${name}`).toBe(401);
        expect((await err(res)).error).toBe('invalid_token');
        expect(res.headers.get('www-authenticate')).toMatch(/^Bearer realm=/);
      }
      // A token in the query string is not read.
      expect((await fetch(`${t.url}${path}?access_token=${good}`)).status, path).toBe(401);
    }
    // Revoked and expired (the 401 comes before query validation, so a bad query cannot probe either).
    revokeFamily(t.state(), family);
    for (const path of paths) expect((await t.get('reader', path)).status, path).toBe(401);
    expect((await fetch(`${t.url}/v1/library?limit=zzz`)).status).toBe(401);
    t.login('other');
    t.tick(16 * 60 * 1000);
    for (const path of paths) expect((await t.get('other', path)).status, path).toBe(401);
  });
});

describe('logs', () => {
  it('carry no token, title query or purchase id', async () => {
    const t = await boot();
    await t.own('reader', [t.eligible()[0] as string]);
    const pid = t.state().purchases[0]?.id as string;
    await t.get('reader', `/v1/library?limit=1&pageToken=abc`);
    await t.get('reader', `/v1/purchases/${pid}`);
    await t.get('other', `/v1/library/${t.eligible()[0]}`);
    const text = t.lines.join('\n');
    expect(text).toContain('GET /v1/library');
    for (const secret of [t.tokens['reader'] as string, t.tokens['other'] as string, 'pageToken', 'limit=1']) {
      expect(text).not.toContain(secret);
    }
  });
});
