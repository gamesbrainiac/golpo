import { createDecipheriv, createHash, randomBytes } from 'node:crypto';
import { inspect } from 'node:util';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { issueFamily, revokeFamily } from '../src/oauth/tokens.ts';
import type { RouteModule } from '../src/service.ts';
import type { MockState } from '../src/state/store.ts';
import { TOKEN, start } from './helpers.ts';

const CLIENT = 'org.golpo.mockstore';
const SECRET = Buffer.from('a0'.repeat(32), 'hex');
const T0 = Date.parse('2026-03-01T10:00:00.000Z');
const JSON_TYPE = { 'content-type': 'application/json' };
const STORE_CB = 'golpo-plugin://callback/org.golpo.mockstore';
const PASSWORD = 'golpo-test-password';

interface LicenceFile {
  chapterIndex: number;
  quality: string;
  url: string;
  sizeBytes: number;
  sha256: string;
  iv: string;
  mimeType: string;
}
interface Licence {
  scheme: string;
  key: string;
  perFile: boolean;
  quality: string;
  titleId: string;
  expiresAt: string;
  files: LicenceFile[];
}
interface Chapter {
  index: number;
  audioSha256: string;
  audio: Record<string, { sha256: string; sizeBytes: number }>;
}

/** A file without its URL: what must not change between licences. */
const stable = (f: LicenceFile) => ({ ...f, url: undefined });
const sha256 = (b: Buffer): string => createHash('sha256').update(b).digest('hex');

/** Independent decryption: only what the licence returned goes in. */
function decrypt(ciphertext: Buffer, key: string, iv: string): Buffer {
  const d = createDecipheriv('aes-256-ctr', Buffer.from(key, 'base64'), Buffer.from(iv, 'base64'));
  return Buffer.concat([d.update(ciphertext), d.final()]);
}

async function boot(extra: { extraModules?: readonly RouteModule[] } = {}) {
  let now = T0;
  const lines: string[] = [];
  const { app, url } = await start({
    clock: () => now,
    log: (l) => lines.push(l),
    controlToken: TOKEN,
    contentSecret: SECRET,
    ...extra,
  });
  const state = (): MockState => app.service.store.state;
  const tokens: Record<string, string> = {};
  const refreshTokens: Record<string, string> = {};
  const signIn = (user: string): string => {
    const account = state().accounts.find((a) => a.username === user);
    if (!account) throw new Error(`no seeded user ${user}`);
    const t = issueFamily(state(), account.id, CLIENT, now);
    tokens[user] = t.accessToken;
    refreshTokens[user] = t.refreshToken;
    return t.accessToken;
  };
  for (const user of ['reader', 'empty', 'other']) signIn(user);
  const authHeader = (user: string): Record<string, string> => ({ authorization: `Bearer ${tokens[user]}` });
  const buy = async (user: string, titleId: string): Promise<{ id: string }> => {
    const res = await fetch(`${url}/v1/purchases`, {
      method: 'POST',
      headers: { ...JSON_TYPE, ...authHeader(user), 'idempotency-key': `key-${user}-${titleId}-0123456789` },
      body: JSON.stringify({ titleId, method: 'credit' }),
    });
    expect(res.status).toBe(201);
    return (await res.json()) as { id: string };
  };
  const rawLicence = (user: string | null, titleId: string, query = '', headers: Record<string, string> = {}) =>
    fetch(`${url}/v1/titles/${titleId}/licence${query}`, { headers: { ...(user ? authHeader(user) : {}), ...headers } });
  const licence = async (user: string, titleId: string, query = ''): Promise<Licence> => {
    const res = await rawLicence(user, titleId, query);
    expect(res.status).toBe(200);
    return (await res.json()) as Licence;
  };
  const download = (file: LicenceFile, headers: Record<string, string> = {}) => fetch(`${url}${file.url}`, { headers });
  const chapters = async (titleId: string): Promise<Chapter[]> =>
    ((await (await fetch(`${url}/v1/titles/${titleId}`)).json()) as { chapters: Chapter[] }).chapters;
  return {
    app, url, lines, state, tokens, refreshTokens, signIn, buy, rawLicence, licence, download, chapters, authHeader,
    tick: (ms: number) => (now += ms),
    now: () => now,
  };
}

const multiChapterTitle = (t: Awaited<ReturnType<typeof boot>>): string => {
  const title = t.state().titles.find((x) => x.creditEligible && x.marketplaces.includes('us') && x.chapters.length > 1);
  if (!title) throw new Error('no multi-chapter credit title in the seed');
  return title.id;
};

describe('licence for an owned title', () => {
  it('downloads and decrypts every file of each quality from the licence alone', async () => {
    const t = await boot();
    const titleId = multiChapterTitle(t);
    await t.buy('reader', titleId);
    const plain = await t.chapters(titleId);
    expect(plain.length).toBeGreaterThan(1);
    for (const quality of ['standard', 'high']) {
      const lic = await t.licence('reader', titleId, `?quality=${quality}`);
      expect(lic.quality).toBe(quality);
      expect(lic.files).toHaveLength(plain.length);
      for (const [i, file] of lic.files.entries()) {
        expect(file.chapterIndex).toBe(i);
        expect(file.quality).toBe(quality);
        // No bearer token: the signature in the URL is the credential.
        const res = await t.download(file);
        expect(res.status).toBe(200);
        const body = Buffer.from(await res.arrayBuffer());
        expect(body.length).toBe(file.sizeBytes);
        expect(sha256(body)).toBe(file.sha256);
        const plainBytes = decrypt(body, lic.key, file.iv);
        const expected = plain[i]?.audio[quality];
        expect(sha256(plainBytes)).toBe(expected?.sha256);
        if (quality === 'standard') expect(sha256(plainBytes)).toBe(plain[i]?.audioSha256);
        expect(file.sizeBytes).toBe(expected?.sizeBytes);
      }
    }
  });

  it('defaults to standard quality', async () => {
    const t = await boot();
    await t.buy('reader', 'dracula');
    const lic = await t.licence('reader', 'dracula');
    expect(lic.quality).toBe('standard');
    expect(lic.files.every((f) => f.quality === 'standard')).toBe(true);
    expect(await t.licence('reader', 'dracula', '?quality=standard')).toEqual(lic);
  });

  it('has the response shape the app descriptor needs', async () => {
    const t = await boot();
    await t.buy('reader', 'dracula');
    const lic = await t.licence('reader', 'dracula', '?quality=high');
    expect(Object.keys(lic).sort()).toEqual(['expiresAt', 'files', 'key', 'perFile', 'quality', 'scheme', 'titleId']);
    expect(lic.scheme).toBe('aes-256-ctr');
    expect(lic.perFile).toBe(true);
    expect(lic.titleId).toBe('dracula');
    // Canonical standard base64 (the app refuses anything else), exact lengths.
    const canonical = (b64: string, bytes: number) => {
      const raw = Buffer.from(b64, 'base64');
      expect(raw.length).toBe(bytes);
      expect(raw.toString('base64')).toBe(b64);
      expect(b64).toMatch(/^[A-Za-z0-9+/]+={0,2}$/);
    };
    canonical(lic.key, 32);
    expect(new Date(lic.expiresAt).toISOString()).toBe(lic.expiresAt);
    expect(Date.parse(lic.expiresAt)).toBe(t.now() + 600_000);
    const urls = new Set<string>();
    let total = 0;
    for (const f of lic.files) {
      expect(Object.keys(f).sort()).toEqual(['chapterIndex', 'iv', 'mimeType', 'quality', 'sha256', 'sizeBytes', 'url']);
      canonical(f.iv, 16);
      expect(f.sha256).toMatch(/^[0-9a-f]{64}$/);
      expect(Number.isInteger(f.sizeBytes) && f.sizeBytes >= 1 && f.sizeBytes <= 68_719_476_736).toBe(true);
      expect(f.mimeType).toMatch(/^[a-z0-9][a-z0-9!#$&^_.+-]*\/[a-z0-9][a-z0-9!#$&^_.+-]*$/);
      expect(f.url).toMatch(/^\/v1\/downloads\/pur_[0-9a-f]{24}\/high\/\d+\?expires=\d+&sig=[A-Za-z0-9_-]{43}$/);
      urls.add(f.url);
      total += f.sizeBytes;
    }
    expect(urls.size).toBe(lic.files.length);
    expect(new Set(lic.files.map((f) => f.iv)).size).toBe(lic.files.length);
    expect(total).toBeLessThanOrEqual(68_719_476_736);
  });

  it('gives two accounts different keys, IVs and ciphertext for the same title', async () => {
    const t = await boot();
    await t.buy('reader', 'dracula');
    await t.buy('other', 'dracula');
    const a = await t.licence('reader', 'dracula');
    const b = await t.licence('other', 'dracula');
    expect(a.key).not.toBe(b.key);
    expect(a.files[0]?.iv).not.toBe(b.files[0]?.iv);
    const ca = Buffer.from(await (await t.download(a.files[0] as LicenceFile)).arrayBuffer());
    const cb = Buffer.from(await (await t.download(b.files[0] as LicenceFile)).arrayBuffer());
    expect(ca.equals(cb)).toBe(false);
    const original = (await t.chapters('dracula'))[0]?.audioSha256;
    expect(sha256(decrypt(ca, a.key, a.files[0]?.iv ?? ''))).toBe(original);
    expect(sha256(decrypt(cb, b.key, b.files[0]?.iv ?? ''))).toBe(original);
    expect(sha256(decrypt(cb, a.key, b.files[0]?.iv ?? ''))).not.toBe(original);
  });

  it('repeat calls keep key, IVs, sizes and digests and issue fresh URLs with a later expiry', async () => {
    const t = await boot();
    await t.buy('reader', 'dracula');
    const first = await t.licence('reader', 'dracula');
    t.tick(5_000);
    const second = await t.licence('reader', 'dracula');
    expect(second.key).toBe(first.key);
    expect(second.files.map(stable)).toEqual(first.files.map(stable));
    expect(Date.parse(second.expiresAt)).toBe(Date.parse(first.expiresAt) + 5_000);
    for (const [i, f] of second.files.entries()) expect(f.url).not.toBe(first.files[i]?.url);
  });

  it('refreshes expired URLs: the old URL stops on the clock, the fresh one works', async () => {
    const t = await boot();
    await t.buy('reader', 'dracula');
    const first = await t.licence('reader', 'dracula');
    const old = first.files[0] as LicenceFile;
    expect((await t.download(old)).status).toBe(200);
    t.tick(599_999);
    expect((await t.download(old)).status).toBe(200);
    t.tick(1);
    const expired = await t.download(old);
    expect(expired.status).toBe(403);
    expect(((await expired.json()) as { error: string }).error).toBe('url-expired');
    const second = await t.licence('reader', 'dracula');
    expect(second.key).toBe(first.key);
    expect(second.files[0]?.iv).toBe(old.iv);
    const fresh = await t.download(second.files[0] as LicenceFile);
    expect(fresh.status).toBe(200);
    expect(sha256(Buffer.from(await fresh.arrayBuffer()))).toBe(old.sha256);
  });

  it('uses the configured URL lifetime', async () => {
    const t = await boot();
    await t.buy('reader', 'dracula');
    const res = await fetch(`${t.url}/admin/config`, {
      method: 'POST',
      headers: { ...JSON_TYPE, 'x-control-token': TOKEN },
      body: JSON.stringify({ downloadUrlTtlSeconds: 1 }),
    });
    expect(res.status).toBe(200);
    const lic = await t.licence('reader', 'dracula');
    expect(Date.parse(lic.expiresAt)).toBe(t.now() + 1000);
    t.tick(1000);
    expect((await t.download(lic.files[0] as LicenceFile)).status).toBe(403);
  });

  it('serves ranges through a licence URL', async () => {
    const t = await boot();
    await t.buy('reader', 'dracula');
    const lic = await t.licence('reader', 'dracula');
    const file = lic.files[0] as LicenceFile;
    const full = Buffer.from(await (await t.download(file)).arrayBuffer());
    const start = Math.floor(file.sizeBytes / 2) + 3;
    const end = start + 99;
    const res = await t.download(file, { range: `bytes=${start}-${end}` });
    expect(res.status).toBe(206);
    expect(res.headers.get('content-range')).toBe(`bytes ${start}-${end}/${file.sizeBytes}`);
    const part = Buffer.from(await res.arrayBuffer());
    expect(part.equals(full.subarray(start, end + 1))).toBe(true);
    // Decrypt the middle from the licence's IV: counter advanced by floor(start / 16) blocks.
    const plainFull = decrypt(full, lic.key, file.iv);
    const iv = BigInt(`0x${Buffer.from(file.iv, 'base64').toString('hex')}`) + BigInt(Math.floor(start / 16));
    const d = createDecipheriv('aes-256-ctr', Buffer.from(lic.key, 'base64'), Buffer.from(iv.toString(16).padStart(32, '0'), 'hex'));
    d.update(Buffer.alloc(start % 16));
    expect(Buffer.concat([d.update(part), d.final()]).equals(plainFull.subarray(start, end + 1))).toBe(true);
  });

  it('is gone after a reset, and a new purchase gets a new key', async () => {
    const t = await boot();
    await t.buy('reader', 'dracula');
    const before = await t.licence('reader', 'dracula');
    t.app.reset();
    expect((await t.rawLicence('reader', 'dracula')).status).toBe(401);
    t.signIn('reader');
    const denied = await t.rawLicence('reader', 'dracula');
    expect(denied.status).toBe(403);
    expect(((await denied.json()) as { error: string }).error).toBe('not-entitled');
    await t.buy('reader', 'dracula');
    expect((await t.licence('reader', 'dracula')).key).not.toBe(before.key);
  });
});

describe('licence refusals', () => {
  it('answers 403 not-entitled with one body for never purchased and owned by someone else', async () => {
    const t = await boot();
    await t.buy('other', 'dracula');
    const bodies: string[] = [];
    for (const [user, title] of [['reader', 'dracula'], ['reader', 'frankenstein']] as const) {
      const res = await t.rawLicence(user, title);
      expect(res.status).toBe(403);
      expect(res.headers.get('x-golpo-scheme')).toBeNull();
      expect(res.headers.get('cache-control')).toMatch(/no-store/);
      bodies.push(await res.text());
    }
    expect(bodies[0]).toBe(bodies[1]);
    expect(JSON.parse(bodies[0] ?? '')).toMatchObject({ error: 'not-entitled' });
    expect(bodies[0]).not.toContain('dracula');
  });

  it('answers 404 title-not-found for an unknown title', async () => {
    const t = await boot();
    const res = await t.rawLicence('reader', 'no-such-title');
    expect(res.status).toBe(404);
    expect(((await res.json()) as { error: string }).error).toBe('title-not-found');
  });

  it('answers 400 for bad parameters, before ownership is decided', async () => {
    const t = await boot();
    await t.buy('reader', 'dracula');
    for (const query of ['?quality=ultra', '?quality=', '?quality=High', '?quality=standard&quality=high', '?quality=standard%20', '?marketplace=us', '?x=1', '?quality=standard&x=1']) {
      for (const title of ['dracula', 'frankenstein']) {
        const res = await t.rawLicence('reader', title, query);
        expect(res.status, `${title}${query}`).toBe(400);
        const body = (await res.json()) as { error: string };
        expect(['invalid-quality', 'invalid-parameter']).toContain(body.error);
        expect(res.headers.get('x-golpo-scheme')).toBeNull();
      }
    }
  });

  it('answers 401 with the same body in every unauthenticated case', async () => {
    const t = await boot();
    await t.buy('reader', 'dracula');
    const good = t.tokens['reader'] ?? '';
    // An expired token and a revoked family.
    t.signIn('empty');
    const expired = t.tokens['empty'] ?? '';
    const revoked = t.signIn('other');
    revokeFamily(t.state(), t.state().tokenFamilies.at(-1)?.id ?? '');
    t.tick(15 * 60 * 1000 + 1);
    const fresh = t.signIn('reader');
    const cases: Array<[string, Record<string, string>, string, boolean]> = [
      ['no header', {}, '', false],
      ['basic scheme', { authorization: `Basic ${good}` }, '', true],
      ['garbage', { authorization: 'Bearer not-a-token' }, '', true],
      ['empty token', { authorization: 'Bearer ' }, '', true],
      ['expired token', { authorization: `Bearer ${expired}` }, '', true],
      ['revoked token', { authorization: `Bearer ${revoked}` }, '', true],
      ['old token after a new sign-in is still expired', { authorization: `Bearer ${good}` }, '', true],
      ['token in the query only', {}, `?access_token=${fresh}`, false],
      ['token in x-access-token', { 'x-access-token': fresh }, '', false],
    ];
    const bodies = new Set<string>();
    for (const [name, headers, query, withError] of cases) {
      const res = await t.rawLicence(null, 'dracula', query, headers);
      expect(res.status, name).toBe(401);
      expect(res.headers.get('www-authenticate'), name).toContain(withError ? 'error="invalid_token"' : 'realm="golpo-mock-store"');
      expect(res.headers.get('x-golpo-scheme')).toBeNull();
      bodies.add(await res.text());
    }
    expect(bodies.size).toBe(1);
    expect((await t.rawLicence(null, 'dracula', '', { authorization: `Bearer ${fresh}` })).status).toBe(200);
  });

  it('allows only GET', async () => {
    const t = await boot();
    await t.buy('reader', 'dracula');
    for (const method of ['POST', 'HEAD', 'PUT', 'DELETE']) {
      const res = await fetch(`${t.url}/v1/titles/dracula/licence`, { method, headers: t.authHeader('reader') });
      expect(res.status, method).toBe(405);
      expect(res.headers.get('allow')).toBe('GET');
    }
  });
});

describe('licence response hygiene', () => {
  it('is not cacheable, names the scheme and carries no key anywhere but the body', async () => {
    const t = await boot();
    await t.buy('reader', 'dracula');
    const res = await t.rawLicence('reader', 'dracula');
    expect(res.status).toBe(200);
    expect(res.headers.get('cache-control')).toBe('no-store, private');
    expect(res.headers.get('pragma')).toBe('no-cache');
    expect(res.headers.get('x-golpo-scheme')).toBe('golpo-mock-aes');
    expect(res.headers.get('x-golpo-notice')).toMatch(/test fixture/i);
    expect(res.headers.get('x-golpo-notice')).toMatch(/no third-party DRM/i);
    expect(res.headers.get('referrer-policy')).toBe('no-referrer');
    expect(res.headers.get('content-type')).toBe('application/json; charset=utf-8');
    expect(res.headers.get('etag')).toBeNull();
    const lic = JSON.parse(await res.text()) as Licence;
    const forms = keyForms(lic.key);
    for (const [name, value] of res.headers) for (const f of forms) expect(value, name).not.toContain(f);
    for (const file of lic.files) for (const f of forms) expect(file.url).not.toContain(f);
  });

  it('puts the key in no other response', async () => {
    const t = await boot();
    const purchase = await t.buy('reader', 'dracula');
    const lic = await t.licence('reader', 'dracula');
    const forms = keyForms(lic.key);
    const calls: Array<Promise<Response>> = [
      fetch(`${t.url}/v1/purchases/${purchase.id}`, { headers: t.authHeader('reader') }),
      fetch(`${t.url}/v1/library`, { headers: t.authHeader('reader') }),
      fetch(`${t.url}/v1/library/dracula`, { headers: t.authHeader('reader') }),
      fetch(`${t.url}/v1/account`, { headers: t.authHeader('reader') }),
      fetch(`${t.url}/v1/titles/dracula`),
      fetch(`${t.url}/v1/titles?q=dracula`),
      fetch(`${t.url}/about`),
      fetch(`${t.url}/healthz`),
      fetch(`${t.url}${(lic.files[0] as LicenceFile).url}`, { method: 'HEAD' }),
      fetch(`${t.url}${(lic.files[0] as LicenceFile).url}`, { headers: { range: 'bytes=0-31' } }),
      fetch(`${t.url}${(lic.files[0] as LicenceFile).url}x`),
      t.rawLicence('other', 'dracula'),
      t.rawLicence('reader', 'dracula', '?quality=bad'),
      t.rawLicence(null, 'dracula'),
    ];
    for (const res of await Promise.all(calls)) {
      const text = Buffer.from(await res.arrayBuffer()).toString('latin1');
      const headers = [...res.headers].map(([k, v]) => `${k}: ${v}`).join('\n');
      for (const f of forms) {
        expect(headers).not.toContain(f);
        if (!res.url.includes('/downloads/') || res.status !== 200) expect(text).not.toContain(f);
      }
    }
  });

  it('matches the constraints the app puts on a descriptor built one to one from it', async () => {
    const t = await boot();
    await t.buy('reader', 'dracula');
    const lic = await t.licence('reader', 'dracula', '?quality=high');
    const descriptor = {
      files: lic.files.map((f) => ({ url: `https://mock-store.golpo.test${f.url}`, sizeBytes: f.sizeBytes, mimeType: f.mimeType, sha256: f.sha256, iv: f.iv })),
      contentKey: { scheme: lic.scheme, key: lic.key, perFile: lic.perFile },
      expiresAt: lic.expiresAt,
    };
    expect(descriptor.contentKey.scheme).toBe('aes-256-ctr');
    expect(descriptor.files.every((f) => new URL(f.url).protocol === 'https:')).toBe(true);
    expect(new Set(descriptor.files.map((f) => f.url)).size).toBe(descriptor.files.length);
    expect(descriptor.files.every((f) => !('iv' in descriptor.contentKey) && f.iv.length === 24)).toBe(true);
  });
});

/** The ways a key could be written into a log or a URL. */
function keyForms(keyB64: string): string[] {
  const key = Buffer.from(keyB64, 'base64');
  return [key.toString('base64'), key.toString('base64').replace(/=+$/, ''), key.toString('base64url'), key.toString('hex'), key.toString('hex').toUpperCase()];
}

describe('log scrubbing', () => {
  const written: string[] = [];
  afterEach(() => {
    vi.restoreAllMocks();
    written.length = 0;
  });

  function captureProcessOutput(): void {
    const sink = (...args: unknown[]): boolean => {
      written.push(args.map((a) => (typeof a === 'string' ? a : inspect(a))).join(' '));
      return true;
    };
    for (const name of ['log', 'info', 'warn', 'error', 'debug', 'trace'] as const) vi.spyOn(console, name).mockImplementation((...a: unknown[]) => void sink(...a));
    vi.spyOn(process.stdout, 'write').mockImplementation((chunk: unknown) => sink(chunk as string));
    vi.spyOn(process.stderr, 'write').mockImplementation((chunk: unknown) => sink(chunk as string));
  }

  /** Real browser sign-in so the real code, password and token exchange also pass the logger. */
  async function browserSignIn(t: Awaited<ReturnType<typeof boot>>) {
    const verifier = randomBytes(32).toString('base64url');
    const challenge = createHash('sha256').update(verifier).digest('base64url');
    const query = new URLSearchParams({
      response_type: 'code', client_id: CLIENT, redirect_uri: STORE_CB, state: 'st', code_challenge: challenge, code_challenge_method: 'S256',
    }).toString();
    const page = await fetch(`${t.url}/oauth/authorize?${query}`);
    const formToken = /name="form_token" value="([^"]*)"/.exec(await page.text())?.[1] ?? '';
    const res = await fetch(`${t.url}/oauth/authorize?${query}`, {
      method: 'POST', redirect: 'manual', headers: { 'content-type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams({ username: 'reader', password: PASSWORD, form_token: formToken }),
    });
    const code = new URL(res.headers.get('location') ?? 'x:').searchParams.get('code') ?? '';
    const form = (body: Record<string, string>) =>
      fetch(`${t.url}/oauth/token`, { method: 'POST', headers: { 'content-type': 'application/x-www-form-urlencoded' }, body: new URLSearchParams(body) });
    const first = (await (await form({ grant_type: 'authorization_code', code, code_verifier: verifier, redirect_uri: STORE_CB, client_id: CLIENT })).json()) as {
      access_token: string; refresh_token: string;
    };
    const second = (await (await form({ grant_type: 'refresh_token', refresh_token: first.refresh_token, client_id: CLIENT })).json()) as {
      access_token: string; refresh_token: string;
    };
    // Reuse of the rotated token: the error path of a token flow.
    await form({ grant_type: 'refresh_token', refresh_token: first.refresh_token, client_id: CLIENT });
    return { code, verifier, tokens: [first.access_token, first.refresh_token, second.access_token, second.refresh_token] };
  }

  it('keeps key material, signatures, tokens and the master secret out of every log', async () => {
    captureProcessOutput();
    const probes: RouteModule = () => [
      { method: 'GET', path: '/test/boom', handler: () => { throw new Error(`failure with ${Buffer.from(SECRET).toString('hex')}`); } },
      { method: 'GET', path: '/test/reject', handler: () => Promise.reject(new TypeError('async failure')) },
      { method: 'GET', path: '/test/odd', handler: () => { throw 'a string with secrets'; } },
    ];
    const t = await boot({ extraModules: [probes] });
    const signIn = await browserSignIn(t);
    const secrets: string[] = [];
    const add = (...values: string[]) => secrets.push(...values.filter((v) => v.length >= 8));

    const purchase = await t.buy('reader', 'dracula');
    await t.buy('other', 'dracula');
    const identities = t.state().purchases.map((p) => ({ id: p.id, accountId: p.accountId, titleId: p.titleId }));
    expect(identities).toHaveLength(2);
    const urls: string[] = [];
    const bearer: string[] = [...signIn.tokens, t.tokens['reader'] ?? '', t.tokens['other'] ?? '', ...Object.values(t.refreshTokens)];
    for (const user of ['reader', 'other']) {
      for (const quality of ['standard', 'high']) {
        const lic = await t.licence(user, 'dracula', `?quality=${quality}`);
        add(...keyForms(lic.key));
        for (const f of lic.files) {
          urls.push(f.url);
          const q = new URL(f.url, 'http://x').searchParams;
          add(q.get('sig') ?? '');
        }
      }
    }
    // Failed licence calls.
    await t.rawLicence('reader', 'frankenstein');
    await t.rawLicence('reader', 'nope');
    await t.rawLicence('reader', 'dracula', '?quality=bad&sig=abcdefgh12345678');
    await t.rawLicence(null, 'dracula');
    await t.rawLicence(null, 'dracula', '', { authorization: 'Bearer wrong-token-value-123456' });
    add('wrong-token-value-123456', 'abcdefgh12345678');
    // Downloads with valid and invalid signatures, ranges, tampering, expiry.
    for (const u of urls.slice(0, 4)) {
      await fetch(`${t.url}${u}`);
      await fetch(`${t.url}${u}`, { headers: { range: 'bytes=0-15' } });
      await fetch(`${t.url}${u.replace(/sig=./, 'sig=A')}`);
      await fetch(`${t.url}${u.replace(/expires=\d/, 'expires=9')}`);
      await fetch(`${t.url}${u}&extra=1`);
      add(new URL(u, 'http://x').searchParams.get('sig') ?? '');
    }
    t.tick(601_000);
    for (const u of urls.slice(0, 2)) await fetch(`${t.url}${u}`);
    // Internal errors.
    for (const path of ['/test/boom', '/test/reject', '/test/odd']) {
      const res = await fetch(`${t.url}${path}`);
      expect(res.status).toBe(500);
      const body = await res.text();
      for (const s of secrets) expect(body).not.toContain(s);
    }
    // Secrets that must never be logged: master secret, derived purchase keys and IV prefixes, tokens, password.
    add(SECRET.toString('hex'), SECRET.toString('base64'), SECRET.toString('base64url'));
    for (const id of identities) {
      const key = t.app.service.content.contentKeyFor(id);
      add(...keyForms(key.toString('base64')));
      const iv = t.app.service.content.ivFor(id, { quality: 'standard', chapterIndex: 0 });
      const prefix = iv.subarray(0, 4);
      add(prefix.toString('hex'), prefix.toString('base64'), prefix.toString('base64url'));
    }
    add(...bearer, signIn.code, signIn.verifier, PASSWORD);
    void purchase;

    const everything = [...t.lines, ...written].join('\n');
    expect(t.lines.length).toBeGreaterThan(40);
    expect(t.lines.some((l) => l.startsWith('internal error: '))).toBe(true);
    expect(t.lines.some((l) => l.includes('/v1/titles/dracula/licence 200'))).toBe(true);
    for (const secret of secrets) expect(everything, `a log line holds ${secret.slice(0, 6)}...`).not.toContain(secret);
    // The logger drops queries altogether, so signatures cannot appear even under a new spelling.
    expect(everything).not.toMatch(/sig=|expires=|quality=|access_token|authorization|bearer/i);
    for (const line of t.lines) expect(line).toMatch(/^(?:[A-Z]+ \/\S* \d{3} \d+ms|internal error: \w+)$/);
  });
});
