import { createCipheriv, createDecipheriv, createHash, createHmac } from 'node:crypto';
import { readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { inspect } from 'node:util';
import { describe, expect, it } from 'vitest';
import { QUALITIES } from '../src/catalogue/audio.ts';
import type { Quality } from '../src/catalogue/audio.ts';
import { chapterAudio, chapterInfo } from '../src/catalogue/files.ts';
import { configFromEnv } from '../src/config.ts';
import { ContentProtection, parseContentSecret } from '../src/content/index.ts';
import type { PurchaseIdentity } from '../src/content/index.ts';
import { MAX_FILE_BYTES, counterAt, encryptAll, encryptRange, fileIv } from '../src/content/cipher.ts';
import { HKDF_SALT, SCHEME_VERSION, lengthPrefixed } from '../src/content/derive.ts';
import { parseByteRange } from '../src/content/range.ts';
import { issueFamily } from '../src/oauth/tokens.ts';
import type { MockState } from '../src/state/store.ts';
import { TOKEN, start } from './helpers.ts';

const CLIENT = 'org.golpo.mockstore';
const SECRET_HEX = '000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f';
const SECRET = Buffer.from(SECRET_HEX, 'hex');
const VECTOR_FILE = join(dirname(fileURLToPath(import.meta.url)), 'vectors', 'golpo-mock-aes.json');
const T0 = Date.parse('2026-03-01T10:00:00.000Z');

// ---------------------------------------------------------------- independent reference implementations

/** RFC 5869 HKDF-SHA-256 written out with HMAC, independent of node's hkdfSync. */
function referenceHkdf(ikm: Buffer, salt: Buffer, info: Buffer, length: number): Buffer {
  const prk = createHmac('sha256', salt).update(ikm).digest();
  const blocks: Buffer[] = [];
  let prev = Buffer.alloc(0);
  for (let i = 1; Buffer.concat(blocks).length < length; i++) {
    prev = createHmac('sha256', prk).update(Buffer.concat([prev, info, Buffer.from([i])])).digest();
    blocks.push(prev);
  }
  return Buffer.concat(blocks).subarray(0, length);
}

/** Decrypts with node's own decipher from the IV the app would get: never calls the code under test. */
function decrypt(ciphertext: Buffer, keyB64: string, ivB64: string): Buffer {
  const d = createDecipheriv('aes-256-ctr', Buffer.from(keyB64, 'base64'), Buffer.from(ivB64, 'base64'));
  return Buffer.concat([d.update(ciphertext), d.final()]);
}

const sha256 = (b: Uint8Array): string => createHash('sha256').update(b).digest('hex');

/** Small seeded PRNG (mulberry32) so the property tests are reproducible. */
function prng(seed: number): () => number {
  let a = seed >>> 0;
  return () => {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = a;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

// ---------------------------------------------------------------- service fixture

async function boot(options: { secret?: Buffer | null } = {}) {
  let now = T0;
  const lines: string[] = [];
  const secret = options.secret === undefined ? SECRET : options.secret;
  const { app, url } = await start({
    clock: () => now,
    log: (l) => lines.push(l),
    controlToken: TOKEN,
    ...(secret === null ? {} : { contentSecret: secret }),
  });
  const state = (): MockState => app.service.store.state;
  const tokens: Record<string, string> = {};
  for (const user of ['reader', 'other', 'empty']) {
    const account = state().accounts.find((a) => a.username === user);
    if (!account) throw new Error(user);
    tokens[user] = issueFamily(state(), account.id, CLIENT, now).accessToken;
  }
  let n = 0;
  const buy = async (user: string, titleId: string) => {
    const res = await fetch(`${url}/v1/purchases`, {
      method: 'POST',
      body: JSON.stringify({ titleId, method: 'credit' }),
      headers: { 'content-type': 'application/json', authorization: `Bearer ${tokens[user]}`, 'idempotency-key': `crypto-key-${String(++n).padStart(8, '0')}` },
    });
    expect(res.status, await res.clone().text()).toBe(201);
    const id = ((await res.json()) as { id: string }).id;
    const p = state().purchases.find((x) => x.id === id);
    if (!p) throw new Error('purchase not recorded');
    return p;
  };
  const titleOf = (id: string) => {
    const t = state().titles.find((x) => x.id === id);
    if (!t) throw new Error(id);
    return t;
  };
  const content = app.service.content;
  const signed = (p: PurchaseIdentity, quality: Quality, chapterIndex: number) =>
    content.signedFileUrl(p, { quality, chapterIndex }, now, state().settings.downloadUrlTtlSeconds);
  const get = (path: string, headers: Record<string, string> = {}, method = 'GET') => fetch(`${url}${path}`, { method, headers });
  const body = async (res: Response) => Buffer.from(await res.arrayBuffer());
  return {
    app,
    url,
    lines,
    state,
    tokens,
    buy,
    titleOf,
    content,
    signed,
    get,
    body,
    setNow: (ms: number) => (now = ms),
    now: () => now,
  };
}

const errorOf = async (res: Response) => ((await res.json()) as { error: string }).error;

// ---------------------------------------------------------------- key derivation

describe('key derivation', () => {
  const purchase: PurchaseIdentity = { id: 'pur_000000000000000000000001', accountId: 'u-reader', titleId: 'dracula' };

  it('length-prefixes every field so no two field lists share an encoding', () => {
    expect(lengthPrefixed(['ab', 'c']).toString('hex')).toBe('000261620001' + '63');
    expect(lengthPrefixed(['a', 'bc']).equals(lengthPrefixed(['ab', 'c']))).toBe(false);
    expect(lengthPrefixed(['', 'abc']).equals(lengthPrefixed(['abc', '']))).toBe(false);
    expect(lengthPrefixed(['é']).toString('hex')).toBe('0002c3a9');
  });

  it('is HKDF-SHA-256 over the secret with the documented salt and info (independent HKDF)', () => {
    const c = new ContentProtection(SECRET);
    const info = lengthPrefixed([SCHEME_VERSION, 'content-key', 'u-reader', 'dracula', purchase.id]);
    const expected = referenceHkdf(SECRET, HKDF_SALT, info, 32);
    expect(c.contentKeyFor(purchase).equals(expected)).toBe(true);
    const prefixInfo = lengthPrefixed([SCHEME_VERSION, 'iv-prefix', 'u-reader', 'dracula', purchase.id]);
    expect(c.ivFor(purchase, { quality: 'standard', chapterIndex: 0 }).subarray(0, 4).equals(referenceHkdf(SECRET, HKDF_SALT, prefixInfo, 4))).toBe(true);
  });

  it('matches the pinned known-answer values for a fixed secret and purchase', () => {
    const c = new ContentProtection(SECRET);
    expect(c.contentKeyFor(purchase).toString('hex')).toBe(PINNED.key);
    expect(c.ivFor(purchase, { quality: 'standard', chapterIndex: 0 }).toString('hex')).toBe(PINNED.ivStandard0);
    expect(c.ivFor(purchase, { quality: 'high', chapterIndex: 2 }).toString('hex')).toBe(PINNED.ivHigh2);
  });

  it('gives every purchase, account and title its own key and IV prefix', () => {
    const c = new ContentProtection(SECRET);
    const variants: PurchaseIdentity[] = [
      purchase,
      { ...purchase, id: 'pur_000000000000000000000002' },
      { ...purchase, accountId: 'u-other' },
      { ...purchase, titleId: 'moby-dick' },
      // Shifting a character between fields must not collide (length-prefixed encoding).
      { id: purchase.id, accountId: 'u-reade', titleId: 'rdracula' },
    ];
    const keys = new Set(variants.map((p) => c.contentKeyFor(p).toString('hex')));
    const prefixes = new Set(variants.map((p) => c.ivFor(p, { quality: 'standard', chapterIndex: 0 }).subarray(0, 4).toString('hex')));
    expect(keys.size).toBe(variants.length);
    expect(prefixes.size).toBe(variants.length);
  });

  it('is deterministic for a configured secret and differs for a fresh random one', () => {
    const a = new ContentProtection(Buffer.from(SECRET));
    const b = new ContentProtection(Buffer.from(SECRET));
    const r = ContentProtection.random();
    expect(a.contentKeyFor(purchase).equals(b.contentKeyFor(purchase))).toBe(true);
    expect(a.signedFileUrl(purchase, { quality: 'standard', chapterIndex: 0 }, T0, 600)).toEqual(
      b.signedFileUrl(purchase, { quality: 'standard', chapterIndex: 0 }, T0, 600),
    );
    expect(a.contentKeyFor(purchase).equals(r.contentKeyFor(purchase))).toBe(false);
    expect(a.signedFileUrl(purchase, { quality: 'standard', chapterIndex: 0 }, T0, 600).url).not.toBe(
      r.signedFileUrl(purchase, { quality: 'standard', chapterIndex: 0 }, T0, 600).url,
    );
  });

  it('refuses a short master secret and parses the environment variable strictly without echoing it', () => {
    expect(() => new ContentProtection(Buffer.alloc(31))).toThrow(/at least 32 bytes/);
    expect(parseContentSecret(SECRET_HEX).equals(SECRET)).toBe(true);
    for (const bad of ['', 'zz'.repeat(32), '00'.repeat(31), '0'.repeat(65), '00'.repeat(129), ` ${SECRET_HEX}`]) {
      let message = '';
      try {
        parseContentSecret(bad);
      } catch (e) {
        message = (e as Error).message;
      }
      expect(message, bad).toMatch(/MOCK_STORE_CONTENT_SECRET must be/);
      if (bad.length > 0) expect(message).not.toContain(bad.trim());
    }
    expect(configFromEnv({}).contentSecret).toBeNull();
    expect(configFromEnv({ MOCK_STORE_CONTENT_SECRET: SECRET_HEX }).contentSecret?.equals(SECRET)).toBe(true);
    expect(() => configFromEnv({ MOCK_STORE_CONTENT_SECRET: 'abc' })).toThrow(/MOCK_STORE_CONTENT_SECRET/);
  });
});

// ---------------------------------------------------------------- the counter block

describe('AES-256-CTR counter layout', () => {
  it('increments the IV as one 128-bit big-endian integer, as the app and node do', () => {
    const iv = Buffer.from('0000000000000000ffffffffffffffff', 'hex');
    expect(counterAt(iv, 1).toString('hex')).toBe('00000000000000010000000000000000');
    expect(counterAt(Buffer.alloc(16, 0xff), 1).toString('hex')).toBe('00000000000000000000000000000000');
    expect(counterAt(Buffer.from('000102030405060708090a0b0c0d0e0f', 'hex'), 0x1234).toString('hex')).toBe('000102030405060708090a0b0c0d2043');
    // node's aes-256-ctr carries across byte 8 too: the second keystream block is AES(key, IV + 1).
    const key = Buffer.alloc(32, 7);
    const ks = createCipheriv('aes-256-ctr', key, iv).update(Buffer.alloc(32));
    const ecb = createCipheriv('aes-256-ecb', key, null).setAutoPadding(false);
    const expected = ecb.update(Buffer.concat([iv, counterAt(iv, 1)]));
    expect(ks.equals(expected)).toBe(true);
  });

  it('lays out prefix, quality, chapter and a zero block counter', () => {
    const prefix = Buffer.from('a1b2c3d4', 'hex');
    expect(fileIv(prefix, { quality: 'standard', chapterIndex: 0 }).toString('hex')).toBe('a1b2c3d4010000000000000000000000');
    expect(fileIv(prefix, { quality: 'high', chapterIndex: 0x0a0b0c }).toString('hex')).toBe('a1b2c3d4020a0b0c0000000000000000');
    expect(() => fileIv(prefix, { quality: 'standard', chapterIndex: 0x1000000 })).toThrow(RangeError);
    expect(() => fileIv(prefix, { quality: 'standard', chapterIndex: -1 })).toThrow(RangeError);
    expect(() => fileIv(Buffer.alloc(3), { quality: 'standard', chapterIndex: 0 })).toThrow(RangeError);
  });

  it('never lets two files of a purchase share a counter block, even at the largest file size', () => {
    const c = new ContentProtection(SECRET);
    const p: PurchaseIdentity = { id: 'pur_x', accountId: 'u-reader', titleId: 'dracula' };
    const maxBlocks = BigInt(Math.ceil(MAX_FILE_BYTES / 16));
    // Lowest and highest counter value of each file, as 128-bit integers.
    const spans: Array<[bigint, bigint]> = [];
    for (const quality of QUALITIES) {
      for (let chapterIndex = 0; chapterIndex < 300; chapterIndex++) {
        const iv = c.ivFor(p, { quality, chapterIndex });
        expect(iv.subarray(8).equals(Buffer.alloc(8)), 'block counter starts at 0').toBe(true);
        const first = BigInt(`0x${iv.toString('hex')}`);
        const last = first + maxBlocks - 1n;
        // No carry out of the low 64 bits: the high half is the same for the whole file, and no 128-bit wrap.
        expect(last >> 64n).toBe(first >> 64n);
        spans.push([first, last]);
      }
    }
    spans.sort((x, y) => (x[0] < y[0] ? -1 : x[0] > y[0] ? 1 : 0));
    for (let i = 1; i < spans.length; i++) expect((spans[i] as [bigint, bigint])[0] > (spans[i - 1] as [bigint, bigint])[1]).toBe(true);
    expect(() => [...encryptRange(Buffer.alloc(32), Buffer.alloc(16), { length: MAX_FILE_BYTES + 1 } as Uint8Array, 0, 0)]).toThrow(/larger/);
  });

  it('seeks to any offset without encrypting from the start (offsets 0, 15, 16, 17, 31, 32, 33 and the end)', () => {
    const key = Buffer.alloc(32, 9);
    const iv = Buffer.from('a1b2c3d4010000010000000000000000', 'hex');
    const plain = Buffer.from(Array.from({ length: 1000 }, (_v, i) => (i * 7) & 0xff));
    const full = encryptAll(key, iv, plain);
    expect(sha256(full)).toBe(PINNED.seekCiphertextSha256);
    for (const startAt of [0, 1, 15, 16, 17, 31, 32, 33, 500, 998, 999]) {
      for (const len of [1, 2, 15, 16, 17, 100]) {
        const end = Math.min(startAt + len - 1, plain.length - 1);
        const part = Buffer.concat([...encryptRange(key, iv, plain, startAt, end)]);
        expect(part.equals(full.subarray(startAt, end + 1)), `${startAt}+${len}`).toBe(true);
      }
    }
    // Independent: decrypting with node from the same IV gives the plain text back.
    expect(decrypt(full, key.toString('base64'), iv.toString('base64')).equals(plain)).toBe(true);
    expect(() => [...encryptRange(key, iv, plain, 0, 1000)]).toThrow(RangeError);
    expect(() => [...encryptRange(key, iv, plain, -1, 3)]).toThrow(RangeError);
  });
});

// ---------------------------------------------------------------- downloads over HTTP

describe('download and decrypt round trip', () => {
  it('decrypts every chapter and quality of two titles to the exact catalogue audio', async () => {
    const t = await boot();
    for (const titleId of ['dracula', 'moby-dick']) {
      const p = await t.buy('reader', titleId);
      const title = t.titleOf(titleId);
      const key = t.content.contentKeyFor(p).toString('base64');
      for (const quality of QUALITIES) {
        for (let i = 0; i < title.chapters.length; i++) {
          const info = t.content.encryptedFileInfo(p, title, { quality, chapterIndex: i });
          const res = await t.get(t.signed(p, quality, i).url);
          expect(res.status).toBe(200);
          const cipher = await t.body(res);
          expect(cipher.length).toBe(info.sizeBytes);
          expect(Number(res.headers.get('content-length'))).toBe(info.sizeBytes);
          expect(sha256(cipher)).toBe(info.sha256);
          const plain = decrypt(cipher, key, info.iv);
          expect(plain.equals(chapterAudio(title, i, quality))).toBe(true);
          expect(sha256(plain)).toBe(chapterInfo(title, i, quality).sha256);
          expect(cipher.equals(plain)).toBe(false);
          expect(res.headers.get('content-type')).toBe('application/octet-stream');
        }
      }
      const details = (await (await t.get(`/v1/titles/${titleId}`)).json()) as { chapters: Array<{ audioSha256: string }> };
      const plain0 = decrypt(await t.body(await t.get(t.signed(p, 'standard', 0).url)), key, t.content.encryptedFileInfo(p, title, { quality: 'standard', chapterIndex: 0 }).iv);
      expect(sha256(plain0)).toBe(details.chapters[0]?.audioSha256);
    }
  });

  it('gives two accounts that buy the same title different keys, IVs and ciphertext; each key decrypts only its own', async () => {
    const t = await boot();
    const a = await t.buy('reader', 'dracula');
    const b = await t.buy('other', 'dracula');
    const title = t.titleOf('dracula');
    const file = { quality: 'standard' as const, chapterIndex: 0 };
    const [ia, ib] = [t.content.encryptedFileInfo(a, title, file), t.content.encryptedFileInfo(b, title, file)];
    const [ka, kb] = [t.content.contentKeyFor(a).toString('base64'), t.content.contentKeyFor(b).toString('base64')];
    expect(ka).not.toBe(kb);
    expect(ia.iv).not.toBe(ib.iv);
    expect(ia.sha256).not.toBe(ib.sha256);
    const ca = await t.body(await t.get(t.signed(a, 'standard', 0).url));
    const cb = await t.body(await t.get(t.signed(b, 'standard', 0).url));
    expect(ca.equals(cb)).toBe(false);
    const original = chapterAudio(title, 0, 'standard');
    expect(decrypt(ca, ka, ia.iv).equals(original)).toBe(true);
    expect(decrypt(cb, kb, ib.iv).equals(original)).toBe(true);
    expect(decrypt(cb, ka, ib.iv).equals(original)).toBe(false);
    expect(decrypt(ca, kb, ia.iv).equals(original)).toBe(false);
    expect(decrypt(cb, ka, ia.iv).equals(original)).toBe(false);
  });

  it('serves the same bytes for the same purchase and file on every request and on a fresh URL', async () => {
    const t = await boot();
    const p = await t.buy('reader', 'dracula');
    const first = await t.body(await t.get(t.signed(p, 'high', 1).url));
    t.setNow(T0 + 5000);
    const second = await t.body(await t.get(t.signed(p, 'high', 1).url));
    expect(second.equals(first)).toBe(true);
  });
});

describe('licence content for the licence endpoint', () => {
  it('lists every chapter in order with fresh URLs, while key, IVs, sizes and digests stay the same', async () => {
    const t = await boot();
    const p = await t.buy('reader', 'dracula');
    const title = t.titleOf('dracula');
    const one = t.content.licenceContent(p, title, 'standard', T0, 600);
    const two = t.content.licenceContent(p, title, 'standard', T0 + 1000, 600);
    expect(one.scheme).toBe('aes-256-ctr');
    expect(one.perFile).toBe(true);
    expect(one.expiresAt).toBe(T0 + 600_000);
    expect(one.files.map((f) => f.chapterIndex)).toEqual(title.chapters.map((_c, i) => i));
    expect(two.key).toBe(one.key);
    expect(two.files.map((f) => [f.iv, f.sizeBytes, f.sha256])).toEqual(one.files.map((f) => [f.iv, f.sizeBytes, f.sha256]));
    expect(two.files.map((f) => f.url)).not.toEqual(one.files.map((f) => f.url));
    // The app's content-key rules (host API 4.8): canonical standard base64 of 32 and 16 bytes.
    const canonical = /^(?:[A-Za-z0-9+/]{4})*(?:[A-Za-z0-9+/]{2}==|[A-Za-z0-9+/]{3}=)?$/;
    expect(one.key).toMatch(canonical);
    expect(Buffer.from(one.key, 'base64')).toHaveLength(32);
    for (const f of one.files) {
      expect(f.iv).toMatch(canonical);
      expect(Buffer.from(f.iv, 'base64')).toHaveLength(16);
      expect(f.sha256).toMatch(/^[0-9a-f]{64}$/);
      expect(f.sizeBytes).toBeGreaterThanOrEqual(1);
      expect(f.mimeType).toBe('audio/mpeg');
      expect(f.url.startsWith('/v1/downloads/')).toBe(true);
    }
    expect(new Set(one.files.map((f) => f.iv)).size).toBe(one.files.length);
    expect(() => t.content.licenceContent(p, t.titleOf('moby-dick'), 'standard', T0, 600)).toThrow(/another title/);
  });
});

// ---------------------------------------------------------------- ranges

describe('range responses over ciphertext', () => {
  async function fileFixture() {
    const t = await boot();
    const p = await t.buy('reader', 'dracula');
    const { url } = t.signed(p, 'standard', 0);
    const full = await t.body(await t.get(url));
    const info = t.content.encryptedFileInfo(p, t.titleOf('dracula'), { quality: 'standard', chapterIndex: 0 });
    const key = t.content.contentKeyFor(p).toString('base64');
    return { t, p, url, full, size: full.length, info, key };
  }

  it('answers every boundary with 206 and the exact bytes and Content-Range', async () => {
    const { t, url, full, size } = await fileFixture();
    const cases: Array<[string, number, number]> = [
      ['bytes=0-0', 0, 0],
      [`bytes=${size - 1}-${size - 1}`, size - 1, size - 1],
      [`bytes=${size - 1}-`, size - 1, size - 1],
      ['bytes=15-16', 15, 16],
      ['bytes=16-16', 16, 16],
      ['bytes=17-40', 17, 40],
      ['bytes=15-', 15, size - 1],
      ['bytes=0-', 0, size - 1],
      ['bytes=-1', size - 1, size - 1],
      ['bytes=-17', size - 17, size - 1],
      [`bytes=-${size + 10}`, 0, size - 1],
      [`bytes=100-${size + 1000}`, 100, size - 1],
      [' bytes=5-9 ', 5, 9],
    ];
    for (const [range, s, e] of cases) {
      const res = await t.get(url, { range });
      expect(res.status, range).toBe(206);
      expect(res.headers.get('content-range'), range).toBe(`bytes ${s}-${e}/${size}`);
      expect(res.headers.get('content-length'), range).toBe(String(e - s + 1));
      expect(res.headers.get('accept-ranges')).toBe('bytes');
      expect((await t.body(res)).equals(full.subarray(s, e + 1)), range).toBe(true);
    }
  });

  it('answers 416 with bytes */size for unsatisfiable ranges and ignores what it does not understand', async () => {
    const { t, url, size } = await fileFixture();
    for (const range of [`bytes=${size}-`, `bytes=${size + 5}-${size + 9}`, 'bytes=9-5', 'bytes=-0', 'bytes=99999999999999999-']) {
      const res = await t.get(url, { range });
      expect(res.status, range).toBe(416);
      expect(res.headers.get('content-range')).toBe(`bytes */${size}`);
      expect(await errorOf(res)).toBe('range-not-satisfiable');
    }
    // Several ranges, other units and malformed values: the whole file (RFC 9110 lets a server ignore them).
    for (const range of ['bytes=0-1,5-6', 'items=1-2', 'bytes=abc', 'bytes=-', 'bytes=1-2-3', 'bytes 0-5', 'bytes=0x10-20']) {
      const res = await t.get(url, { range });
      expect(res.status, range).toBe(200);
      expect(res.headers.get('content-length')).toBe(String(size));
      expect((await t.body(res)).length).toBe(size);
    }
  });

  it('reassembles the full ciphertext and the plain audio from seeded random ranges', async () => {
    const { t, url, full, size, info, key } = await fileFixture();
    for (let seed = 1; seed <= 12; seed++) {
      const rnd = prng(seed);
      const parts: Buffer[] = [];
      let at = 0;
      while (at < size) {
        const len = 1 + Math.floor(rnd() * (rnd() < 0.3 ? 40 : 9000));
        const end = Math.min(size - 1, at + len - 1);
        // Mix the three forms: a-b, a- (for the tail) and -n (when the range ends the file).
        const header = end === size - 1 && rnd() < 0.5 ? (rnd() < 0.5 ? `bytes=${at}-` : `bytes=-${size - at}`) : `bytes=${at}-${end}`;
        const res = await t.get(url, { range: header });
        expect(res.status, header).toBe(206);
        parts.push(await t.body(res));
        at = end + 1;
      }
      const joined = Buffer.concat(parts);
      expect(joined.equals(full), `seed ${seed}`).toBe(true);
      expect(sha256(joined)).toBe(info.sha256);
      expect(decrypt(joined, key, info.iv).equals(chapterAudio(t.titleOf('dracula'), 0, 'standard'))).toBe(true);
    }
  });

  it('supports HEAD with exact lengths and no body', async () => {
    const { t, url, size, info } = await fileFixture();
    const head = await t.get(url, {}, 'HEAD');
    expect(head.status).toBe(200);
    expect(head.headers.get('content-length')).toBe(String(size));
    expect(head.headers.get('etag')).toBe(`"${info.sha256}"`);
    expect((await t.body(head)).length).toBe(0);
    const part = await t.get(url, { range: 'bytes=10-19' }, 'HEAD');
    expect(part.status).toBe(206);
    expect(part.headers.get('content-length')).toBe('10');
    expect(part.headers.get('content-range')).toBe(`bytes 10-19/${size}`);
    expect((await t.get(url, { range: `bytes=${size}-` }, 'HEAD')).status).toBe(416);
  });

  it('carries a strong ETag bound to purchase and file and honours If-Range only on an exact match', async () => {
    const { t, p, url, size, info } = await fileFixture();
    const etag = `"${info.sha256}"`;
    expect((await t.get(url)).headers.get('etag')).toBe(etag);
    const fresh = t.signed(p, 'standard', 0);
    t.setNow(T0 + 1);
    expect((await t.get(t.signed(p, 'standard', 0).url)).headers.get('etag')).toBe(etag);
    expect(fresh.url).not.toBe(t.signed(p, 'standard', 0).url);
    expect((await t.get(t.signed(p, 'standard', 1).url)).headers.get('etag')).not.toBe(etag);
    expect((await t.get(t.signed(p, 'high', 0).url)).headers.get('etag')).not.toBe(etag);
    const other = await t.buy('other', 'dracula');
    expect((await t.get(t.signed(other, 'standard', 0).url)).headers.get('etag')).not.toBe(etag);

    const match = await t.get(url, { range: 'bytes=10-19', 'if-range': etag });
    expect(match.status).toBe(206);
    for (const ifRange of ['"0000"', `W/${etag}`, 'Wed, 21 Oct 2015 07:28:00 GMT', etag.slice(1, -1)]) {
      const res = await t.get(url, { range: 'bytes=10-19', 'if-range': ifRange });
      expect(res.status, ifRange).toBe(200);
      expect((await t.body(res)).length).toBe(size);
    }
  });

  it('parses ranges strictly (unit level)', () => {
    expect(parseByteRange(undefined, 10)).toBeNull();
    expect(parseByteRange('bytes=0-9', 10)).toEqual({ start: 0, end: 9 });
    expect(parseByteRange('bytes=-3', 10)).toEqual({ start: 7, end: 9 });
    expect(parseByteRange('bytes=8-100', 10)).toEqual({ start: 8, end: 9 });
    expect(() => parseByteRange('bytes=10-', 10)).toThrow(/cannot be served/);
    expect(() => parseByteRange('bytes=-1', 0)).toThrow(/cannot be served/);
    expect(parseByteRange('bytes=1-2,3-4', 10)).toBeNull();
  });
});

// ---------------------------------------------------------------- signed URLs

describe('signed expiring URLs', () => {
  it('expires exactly at the boundary on the injectable clock, after the default 10 minutes', async () => {
    const t = await boot();
    const p = await t.buy('reader', 'dracula');
    expect(t.state().settings.downloadUrlTtlSeconds).toBe(600);
    const { url, expiresAt } = t.signed(p, 'standard', 0);
    expect(expiresAt).toBe(T0 + 600_000);
    t.setNow(expiresAt - 1);
    expect((await t.get(url)).status).toBe(200);
    t.setNow(expiresAt);
    const expired = await t.get(url);
    expect(expired.status).toBe(403);
    expect(await errorOf(expired)).toBe('url-expired');
    t.setNow(expiresAt + 3600_000);
    expect(await errorOf(await t.get(url))).toBe('url-expired');
    // A fresh URL works again.
    expect((await t.get(t.signed(p, 'standard', 0).url)).status).toBe(200);
  });

  it('refuses a change to any component with 403 url-invalid', async () => {
    const t = await boot();
    const p = await t.buy('reader', 'dracula');
    const p2 = await t.buy('reader', 'moby-dick');
    const { url, expiresAt } = t.signed(p, 'standard', 0);
    const u = new URL(url, 'http://x');
    const sig = u.searchParams.get('sig') ?? '';
    const exp = u.searchParams.get('expires') ?? '';
    const path = u.pathname;
    const flip = (s: string, i: number) => s.slice(0, i) + (s[i] === 'A' ? 'B' : 'A') + s.slice(i + 1);
    const tampered = [
      path.replace(p.id, p2.id) + u.search, // another purchase of the same account
      path.replace('/standard/', '/high/') + u.search, // another quality
      path.replace(/\/1$/, '/2') + u.search, // another chapter
      `${path}?expires=${expiresAt + 1}&sig=${sig}`, // longer life
      `${path}?expires=${expiresAt - 1}&sig=${sig}`,
      `${path}?expires=${exp}&sig=${flip(sig, 0)}`,
      `${path}?expires=${exp}&sig=${flip(sig, 21)}`,
      `${path}?expires=${exp}&sig=${sig.slice(0, 42)}`, // short
      `${path}?expires=${exp}&sig=${sig}A`, // long
      `${path}?expires=${exp}&sig=${sig.slice(0, 42)}${sig[42] === 'A' ? 'B' : 'A'}`, // last char (also non-canonical bits)
      `${path}?expires=${exp}`, // missing signature
      `${path}?sig=${sig}`, // missing expiry
      path, // nothing
      `${path}?expires=${exp}&sig=${sig}&extra=1`,
      `${path}?expires=${exp}&sig=${sig}&sig=${sig}`,
      `${path}?expires=${exp}&expires=${exp}&sig=${sig}`,
      `${path}?expires=0${exp}&sig=${sig}`, // same number, other spelling
      `${path}?expires=${exp}&sig=${Buffer.from(sig, 'base64url').toString('base64')}`, // other alphabet
      `${path.replace(/\/1$/, '/01')}?expires=${exp}&sig=${sig}`,
      `${path.replace('/standard/', '/Standard/')}?expires=${exp}&sig=${sig}`,
      `${path.replace(/\/1$/, '/0')}?expires=${exp}&sig=${sig}`,
    ];
    for (const target of tampered) {
      const res = await t.get(target);
      expect(res.status, target).toBe(403);
      expect(await errorOf(res), target).toBe('url-invalid');
    }
    // The untouched URL still works, and with the parameters in the other order too.
    expect((await t.get(url)).status).toBe(200);
    expect((await t.get(`${path}?sig=${sig}&expires=${exp}`)).status).toBe(200);
  });

  it('does not let the signature of one file open another', async () => {
    const t = await boot();
    const p = await t.buy('reader', 'dracula');
    const q = await t.buy('other', 'dracula');
    const a = new URL(t.signed(p, 'standard', 0).url, 'http://x');
    const swaps = [
      t.signed(p, 'standard', 1).url,
      t.signed(p, 'high', 0).url,
      t.signed(q, 'standard', 0).url,
    ].map((other) => new URL(other, 'http://x').pathname + a.search);
    for (const target of swaps) expect(await errorOf(await t.get(target)), target).toBe('url-invalid');
  });

  it('needs no bearer token and does not accept one instead of a signature', async () => {
    const t = await boot();
    const p = await t.buy('reader', 'dracula');
    const { url } = t.signed(p, 'standard', 0);
    const path = new URL(url, 'http://x').pathname;
    const bearer = { authorization: `Bearer ${t.tokens['reader']}` };
    const alone = await t.get(path, bearer);
    expect(alone.status).toBe(403);
    expect(await errorOf(alone)).toBe('url-invalid');
    expect((await t.get(url)).status).toBe(200);
    // A header the app may add does not spoil a valid URL, and a foreign token does not matter either.
    expect((await t.get(url, { authorization: `Bearer ${t.tokens['other']}` })).status).toBe(200);
    expect((await t.get(url, { authorization: 'Bearer nonsense' })).status).toBe(200);
  });

  it('answers 403 not-entitled after a reset removed the purchase, and 405 for other methods', async () => {
    const t = await boot();
    const p = await t.buy('reader', 'dracula');
    const { url } = t.signed(p, 'standard', 0);
    t.app.reset();
    const res = await t.get(url);
    expect(res.status).toBe(403);
    expect(await errorOf(res)).toBe('not-entitled');
    const post = await fetch(`${t.url}${url}`, { method: 'POST' });
    expect(post.status).toBe(405);
    // The derivation depends only on the secret and the ids, so the same purchase gives the same key after reset.
    expect(t.content.contentKeyFor(p).equals(new ContentProtection(SECRET).contentKeyFor(p))).toBe(true);
  });

  it('serves a different service secret as different keys and refuses its URLs', async () => {
    const a = await boot({ secret: null });
    const b = await boot({ secret: null });
    const p = await a.buy('reader', 'dracula');
    expect(a.content.contentKeyFor(p).equals(b.content.contentKeyFor(p))).toBe(false);
    // b does not know the purchase, but the signature fails first.
    expect(await errorOf(await b.get(a.signed(p, 'standard', 0).url))).toBe('url-invalid');
    const c = await boot();
    const d = await boot();
    expect(c.content.contentKeyFor(p).equals(d.content.contentKeyFor(p))).toBe(true);
  });
});

// ---------------------------------------------------------------- secrets stay secret

describe('secrets stay out of logs and output', () => {
  it('never writes the master secret, keys, IVs or signatures to the log or to inspect/JSON output', async () => {
    const t = await boot();
    const p = await t.buy('reader', 'dracula');
    const title = t.titleOf('dracula');
    const licence = t.content.licenceContent(p, title, 'standard', T0, 600);
    for (const f of licence.files) {
      await t.get(f.url);
      await t.get(f.url, { range: 'bytes=0-99' });
      await t.get(`${f.url}x`);
    }
    t.setNow(T0 + 601_000);
    await t.get(licence.files[0]?.url ?? '');
    const log = t.lines.join('\n');
    expect(t.lines.length).toBeGreaterThan(licence.files.length * 3);
    const key = t.content.contentKeyFor(p);
    const secrets = [
      SECRET_HEX,
      SECRET.toString('base64'),
      SECRET.toString('base64url'),
      key.toString('hex'),
      key.toString('base64'),
      key.toString('base64url'),
      ...licence.files.flatMap((f) => [f.iv, Buffer.from(f.iv, 'base64').toString('hex'), new URL(f.url, 'http://x').searchParams.get('sig') ?? '']),
    ];
    for (const s of secrets) expect(log.includes(s), 'secret in the log').toBe(false);
    for (const line of t.lines) expect(line).toMatch(/^(GET|HEAD|POST) \/\S* \d{3} \d+ms$/);
    const dump = `${inspect(t.app.service.content, { showHidden: true, depth: 5 })}${JSON.stringify({ c: t.app.service.content })}`;
    for (const s of secrets.slice(0, 6)) expect(dump.includes(s)).toBe(false);
    expect(dump).toContain('redacted');
    const about = await (await t.get('/about')).text();
    for (const s of secrets.slice(0, 3)) expect(about.includes(s)).toBe(false);
  });
});

// ---------------------------------------------------------------- admin configuration

describe('admin configuration of the URL lifetime', () => {
  it('sets downloadUrlTtlSeconds behind the control token, and reset restores the default', async () => {
    const t = await boot();
    const post = (body: unknown, token: string | null = TOKEN) =>
      fetch(`${t.url}/admin/config`, {
        method: 'POST',
        body: JSON.stringify(body),
        headers: { 'content-type': 'application/json', ...(token === null ? {} : { 'x-control-token': token }) },
      });
    expect((await post({ downloadUrlTtlSeconds: 1 }, null)).status).toBe(401);
    expect((await post({ downloadUrlTtlSeconds: 1 }, 'wrong')).status).toBe(401);
    for (const bad of [{ downloadUrlTtlSeconds: 0 }, { downloadUrlTtlSeconds: 1.5 }, { downloadUrlTtlSeconds: '5' }, { downloadUrlTtlSeconds: 86401 }, { other: 1 }, {}]) {
      const res = await post(bad);
      expect(res.status, JSON.stringify(bad)).toBe(400);
      expect(await errorOf(res)).toBe('invalid-request');
    }
    const ok = await post({ downloadUrlTtlSeconds: 1 });
    expect(ok.status).toBe(200);
    expect(await ok.json()).toEqual({ downloadUrlTtlSeconds: 1 });
    expect(t.state().settings.downloadUrlTtlSeconds).toBe(1);
    const p = await t.buy('reader', 'dracula');
    const { url, expiresAt } = t.signed(p, 'standard', 0);
    expect(expiresAt).toBe(T0 + 1000);
    t.setNow(T0 + 1000);
    expect(await errorOf(await t.get(url))).toBe('url-expired');
    await fetch(`${t.url}/admin/reset`, { method: 'POST', headers: { 'x-control-token': TOKEN } });
    expect(t.state().settings.downloadUrlTtlSeconds).toBe(600);
  });
});

// ---------------------------------------------------------------- shared vectors with the app

interface VectorCase {
  name: string;
  quality: Quality;
  chapterIndex: number;
  ivHex: string;
  plaintextHex: string;
  ciphertextHex: string;
  ciphertextSha256: string;
  seeks: Array<{ offset: number; length: number; ciphertextHex: string }>;
}

function buildVectors() {
  const purchase: PurchaseIdentity = { id: 'pur_0123456789abcdef01234567', accountId: 'u-reader', titleId: 'dracula' };
  const c = new ContentProtection(SECRET);
  const key = c.contentKeyFor(purchase);
  const plain = Buffer.from(Array.from({ length: 100 }, (_v, i) => i));
  const cases: VectorCase[] = (
    [
      ['standard', 0],
      ['high', 1],
    ] as const
  ).map(([quality, chapterIndex]) => {
    const iv = c.ivFor(purchase, { quality, chapterIndex });
    const cipher = encryptAll(key, iv, plain);
    return {
      name: `${quality} quality, chapter ${chapterIndex + 1}: bytes 0 to 99`,
      quality,
      chapterIndex,
      ivHex: iv.toString('hex'),
      plaintextHex: plain.toString('hex'),
      ciphertextHex: cipher.toString('hex'),
      ciphertextSha256: sha256(cipher),
      seeks: [
        [15, 3],
        [16, 16],
        [17, 20],
        [99, 1],
      ].map(([offset = 0, length = 0]) => ({ offset, length, ciphertextHex: cipher.subarray(offset, offset + length).toString('hex') })),
    };
  });
  const base = 'https://mock-store.golpo.test';
  return {
    description:
      'Known-answer vectors of the mock store scheme golpo-mock-aes/v1 (tools/mock-store/README.md, "Content protection"). ' +
      'Generated by tools/mock-store/test/crypto.test.ts (UPDATE_VECTORS=1); never edit by hand. The descriptor is in the ' +
      "app's download descriptor encoding (host-api-v1.md 4.8) and decrypting each case's ciphertext with contentKey.key and " +
      "the file's iv under aes-256-ctr must give its plaintext.",
    scheme: SCHEME_VERSION,
    hkdf: { hash: 'sha256', saltUtf8: HKDF_SALT.toString('utf8'), infoFields: [SCHEME_VERSION, 'content-key', 'accountId', 'titleId', 'purchaseId'] },
    masterSecretHex: SECRET_HEX,
    purchase,
    contentKeyHex: key.toString('hex'),
    cases,
    descriptor: {
      contentKey: { scheme: 'aes-256-ctr', key: key.toString('base64'), perFile: true },
      files: cases.map((v) => ({
        url: `${base}/v1/downloads/${purchase.id}/${v.quality}/${v.chapterIndex + 1}?expires=1767225600000&sig=${'A'.repeat(43)}`,
        sizeBytes: v.ciphertextHex.length / 2,
        mimeType: 'audio/mpeg',
        sha256: v.ciphertextSha256,
        iv: Buffer.from(v.ivHex, 'hex').toString('base64'),
      })),
    },
  };
}

describe('shared vectors', () => {
  it('match the committed vector file, which an independent decryption confirms', () => {
    const built = buildVectors();
    const text = `${JSON.stringify(built, null, 2)}\n`;
    if (process.env['UPDATE_VECTORS'] === '1') writeFileSync(VECTOR_FILE, text);
    const committed = readFileSync(VECTOR_FILE, 'utf8');
    expect(committed).toBe(text);
    const v = JSON.parse(committed) as ReturnType<typeof buildVectors>;
    v.cases.forEach((c, i) => {
      const f = v.descriptor.files[i];
      if (!f) throw new Error('missing file');
      const plain = decrypt(Buffer.from(c.ciphertextHex, 'hex'), v.descriptor.contentKey.key, f.iv);
      expect(plain.toString('hex')).toBe(c.plaintextHex);
      for (const s of c.seeks) {
        // Independent seek: node's cipher from counter IV + offset / 16, dropping offset % 16 bytes.
        const iv = BigInt(`0x${c.ivHex}`) + BigInt(Math.floor(s.offset / 16));
        const d = createDecipheriv('aes-256-ctr', Buffer.from(v.contentKeyHex, 'hex'), Buffer.from(iv.toString(16).padStart(32, '0'), 'hex'));
        d.update(Buffer.alloc(s.offset % 16));
        const out = d.update(Buffer.from(s.ciphertextHex, 'hex'));
        expect(out.toString('hex')).toBe(c.plaintextHex.slice(s.offset * 2, (s.offset + s.length) * 2));
      }
    });
    expect(v.contentKeyHex).toBe(PINNED.vectorKey);
  });
});

/** Values pinned from the first run with SECRET; a change here is a change of the scheme. */
const PINNED = {
  key: 'b0c20f06d21acebfcbcfd0f32a65fcce852cfc607083cd294a74ed43a236e629',
  ivStandard0: '8476e5b4010000000000000000000000',
  ivHigh2: '8476e5b4020000020000000000000000',
  seekCiphertextSha256: 'aefe0754b8423e5caa575134a434a83a2e61091ffdb774bc83fd1cab561a6043',
  vectorKey: '308313c724a64318b5d53b595a68c09e153cc80460c5d0d550b96c118c96e58c',
};
