import { spawnSync } from 'node:child_process';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { describe, expect, it } from 'vitest';
import { QUALITIES, generateMp3, sha256Hex } from '../src/catalogue/audio.ts';
import { chapterAudio, chapterInfo, coverImage, sampleAudio } from '../src/catalogue/files.ts';
import { decodePageToken, encodePageToken, normalise } from '../src/catalogue/search.ts';
import { packageDir } from '../src/config.ts';
import { PUBLIC_DOMAIN_LATEST_DEATH_YEAR, parseTitles, titleDurationSeconds } from '../src/state/catalogue-seed.ts';
import { SeedError, loadSeed } from '../src/state/seed.ts';
import { freshState } from '../src/state/store.ts';
import { TOKEN, start } from './helpers.ts';

const seedDir = join(packageDir, 'seed');
const seed = loadSeed(seedDir);

interface Item {
  id: string;
  title: string;
  authors: string[];
  creditEligible: boolean;
  marketplaces: string[];
}
interface Page {
  marketplace: string;
  total: number;
  items: Item[];
  nextPage?: string;
}

async function get(url: string, path: string, headers: Record<string, string> = {}) {
  return fetch(`${url}${path}`, { headers });
}

async function page(url: string, query: string): Promise<Page> {
  const res = await get(url, `/v1/titles?${query}`);
  expect(res.status, query).toBe(200);
  return (await res.json()) as Page;
}

/** Duration of a standard-quality file: whole 208-byte frames after the ID3 tag, 1152 samples at 44.1 kHz each. */
function standardSeconds(file: Buffer): number {
  const tag = 10 + (((file[6] ?? 0) << 21) | ((file[7] ?? 0) << 14) | ((file[8] ?? 0) << 7) | (file[9] ?? 0));
  return (((file.length - tag) / 208) * 1152) / 44100;
}

const keysOf = (v: unknown): string[] =>
  v && typeof v === 'object' ? Object.entries(v).flatMap(([k, x]) => [k, ...keysOf(x)]) : [];

describe('catalogue seed', () => {
  it('has at least 12 public-domain titles with the basis recorded', () => {
    expect(seed.titles.length).toBeGreaterThanOrEqual(12);
    for (const t of seed.titles) {
      expect(t.publicDomain.authorDeathYear, t.id).toBeLessThanOrEqual(PUBLIC_DOMAIN_LATEST_DEATH_YEAR);
      expect(t.publicDomain.firstPublished, t.id).toBeLessThanOrEqual(PUBLIC_DOMAIN_LATEST_DEATH_YEAR);
      expect(t.publicDomain.basis, t.id).toContain(String(t.publicDomain.authorDeathYear));
      expect(t.narrators, t.id).toEqual(['Golpo test audio']);
      expect(titleDurationSeconds(t), t.id).toBeGreaterThan(0);
    }
    expect(new Set(seed.titles.map((t) => t.id)).size).toBe(seed.titles.length);
  });

  it('covers every marketplace case', () => {
    const all = seed.marketplaces;
    expect(seed.titles.some((t) => t.marketplaces.length === all.length)).toBe(true);
    for (const m of all) {
      expect(seed.titles.some((t) => !t.marketplaces.includes(m)), `a title is unavailable in ${m}`).toBe(true);
      expect(seed.titles.some((t) => t.marketplaces.includes(m) && t.creditEligible), `a credit title in ${m}`).toBe(true);
    }
    expect(seed.titles.some((t) => !t.creditEligible)).toBe(true);
    expect(seed.titles.some((t) => t.series)).toBe(true);
    expect(seed.titles.filter((t) => t.marketplaces.length === 1).map((t) => t.marketplaces[0])).toEqual(expect.arrayContaining(['us', 'uk']));
  });

  it('is part of the state and reset restores it', () => {
    const state = freshState(seed);
    expect(state.titles).toEqual(seed.titles);
    expect(state.titles[0]).not.toBe(seed.titles[0]);
  });

  it('rejects malformed titles with a message naming the field', () => {
    const good = JSON.parse(JSON.stringify(seed.titles[0])) as Record<string, unknown>;
    const bad = (patch: Record<string, unknown>) => () => parseTitles([{ ...good, ...patch }], ['us', 'uk', 'de']);
    expect(bad({ price: 5 })).toThrow(/unknown field "price"/);
    expect(bad({ marketplaces: ['xx'] })).toThrow(/unknown marketplace "xx"/);
    expect(bad({ marketplaces: [] })).toThrow(/marketplaces/);
    expect(bad({ id: 'Bad Id' })).toThrow(/titles\[0\]\.id/);
    expect(bad({ creditEligible: 'yes' })).toThrow(/creditEligible/);
    expect(bad({ chapters: [] })).toThrow(/chapters/);
    expect(bad({ chapters: [{ title: 'x', durationSeconds: 61 }] })).toThrow(/durationSeconds/);
    expect(bad({ releaseDate: '1897-13' })).toThrow(/releaseDate/);
    expect(bad({ publicDomain: { firstPublished: 1897, authorDeathYear: 1990, basis: 'x' } })).toThrow(/authorDeathYear/);
    expect(bad({ publicDomain: { firstPublished: 1897, basis: 'x' } })).toThrow(/authorDeathYear/);
    expect(() => parseTitles([good, good], ['us', 'uk', 'de'])).toThrow(/repeats/);
  });

  it('is refused by loadSeed as a SeedError', () => {
    const dir = mkdtempSync(join(tmpdir(), 'mock-store-seed-'));
    try {
      for (const f of ['users.json', 'clients.json']) {
        writeFileSync(join(dir, f), JSON.stringify(f === 'users.json' ? { users: [] } : { clients: [] }));
      }
      writeFileSync(join(dir, 'catalogue.json'), JSON.stringify({ marketplaces: ['us'], titles: [{ id: 'x' }] }));
      expect(() => loadSeed(dir)).toThrow(SeedError);
      expect(() => loadSeed(dir)).toThrow(/catalogue\.json: titles\[x\]\.language/);
    } finally {
      rmSync(dir, { recursive: true, force: true });
    }
  });
});

describe('catalogue search', () => {
  it('finds dracula in us with a credit-eligible flag and no prices', async () => {
    const { url } = await start();
    const body = await page(url, 'q=dracula&marketplace=us');
    expect(body.items.map((t) => t.id)).toEqual(['dracula']);
    expect(body.items[0]?.creditEligible).toBe(true);
    expect(body.items[0]?.marketplaces).toContain('us');
    expect(keysOf(body).filter((k) => /price|cost|amount|currency|money/i.test(k))).toEqual([]);
  });

  it('matches title and author, ignoring case, accents and punctuation, all words required', async () => {
    const { url } = await start();
    expect((await page(url, 'q=CARROLL&marketplace=uk')).items.map((t) => t.id)).toEqual([
      'alice-in-wonderland',
      'through-the-looking-glass',
    ]);
    expect((await page(url, 'q=bronte&marketplace=us')).items.map((t) => t.id)).toEqual(['jane-eyre', 'wuthering-heights']);
    expect((await page(url, 'q=moby%20dick&marketplace=us')).items.map((t) => t.id)).toEqual(['moby-dick']);
    expect((await page(url, 'q=hausm%C3%A4rchen%20grimm&marketplace=de')).items.map((t) => t.id)).toEqual(['kinder-und-hausmaerchen']);
    expect((await page(url, 'q=dickens%20carol&marketplace=us')).items.map((t) => t.id)).toEqual(['a-christmas-carol']);
    expect(normalise('Brontë, C.')).toBe('bronte c');
  });

  it('honours the marketplace and defaults to us', async () => {
    const { url } = await start();
    const ids = async (q: string) => (await page(url, q)).items.map((t) => t.id);
    expect(await ids('q=moby&marketplace=uk')).toEqual([]);
    expect(await ids('q=looking&marketplace=us')).toEqual([]);
    expect(await ids('q=looking&marketplace=uk')).toEqual(['through-the-looking-glass']);
    expect(await ids('q=dorian&marketplace=us')).toEqual([]);
    expect(await ids('q=dorian&marketplace=de')).toEqual(['the-picture-of-dorian-gray']);
    expect(await ids('q=moby')).toEqual(['moby-dick']);
    expect((await page(url, 'q=moby')).marketplace).toBe('us');
    for (const m of seed.marketplaces) {
      const all = await page(url, `marketplace=${m}&limit=50`);
      const expected = seed.titles.filter((t) => t.marketplaces.includes(m));
      expect(all.total).toBe(expected.length);
      expect(all.items.every((t) => t.marketplaces.includes(m))).toBe(true);
    }
  });

  it('answers an empty result for text that matches nothing', async () => {
    const { url } = await start();
    const body = await page(url, 'q=zzzzzz&marketplace=us');
    expect(body).toEqual({ marketplace: 'us', total: 0, items: [] });
  });

  it('refuses an unknown marketplace with 400 unknown-marketplace', async () => {
    const { url } = await start();
    for (const q of ['q=dracula&marketplace=xx', 'q=&marketplace=xx', 'marketplace=US', 'marketplace=']) {
      const res = await get(url, `/v1/titles?${q}`);
      expect(res.status, q).toBe(400);
      expect(((await res.json()) as { error: string }).error).toBe('unknown-marketplace');
    }
    const details = await get(url, '/v1/titles/dracula?marketplace=xx');
    expect(details.status).toBe(400);
  });

  it('pages through every result without duplicates or gaps', async () => {
    const { url } = await start();
    for (const limit of [1, 3, 5, 50]) {
      const seen: string[] = [];
      let token: string | undefined;
      let pages = 0;
      do {
        const body = await page(url, `marketplace=us&limit=${limit}${token ? `&pageToken=${token}` : ''}`);
        expect(body.items.length).toBeLessThanOrEqual(limit);
        seen.push(...body.items.map((t) => t.id));
        token = body.nextPage;
        pages++;
        expect(pages).toBeLessThan(100);
      } while (token);
      const expected = seed.titles.filter((t) => t.marketplaces.includes('us')).map((t) => t.id);
      expect(new Set(seen).size, `limit ${limit}`).toBe(seen.length);
      expect([...seen].sort()).toEqual([...expected].sort());
    }
  });

  it('orders by title and keeps the order across pages', async () => {
    const { url } = await start();
    const all = (await page(url, 'marketplace=de&limit=50')).items.map((t) => normalise(t.title));
    expect(all).toEqual([...all].sort());
    const first = await page(url, 'marketplace=de&limit=2');
    const second = await page(url, `marketplace=de&limit=2&pageToken=${first.nextPage}`);
    expect([...first.items, ...second.items].map((t) => normalise(t.title))).toEqual(all.slice(0, 4));
  });

  it('has no next page on the last page, and the default and maximum limits apply', async () => {
    const { url } = await start();
    const all = await page(url, 'marketplace=us&limit=50');
    expect(all.nextPage).toBeUndefined();
    const dflt = await page(url, 'marketplace=us');
    expect(dflt.items.length).toBe(Math.min(20, dflt.total));
  });

  it('rejects bad limits, queries, parameters and page tokens with 400', async () => {
    const { url } = await start();
    const code = async (q: string) => {
      const res = await get(url, `/v1/titles?${q}`);
      expect(res.status, q).toBe(400);
      return ((await res.json()) as { error: string }).error;
    };
    for (const l of ['0', '51', '-1', 'abc', '1.5', '', '99999999999']) expect(await code(`limit=${l}`)).toBe('invalid-limit');
    expect(await code(`q=${'a'.repeat(201)}`)).toBe('invalid-query');
    expect(await code('q=a%00b')).toBe('invalid-query');
    expect(await code('sort=title')).toBe('invalid-parameter');
    expect(await code('q=a&q=b')).toBe('invalid-parameter');

    const first = await page(url, 'q=a&marketplace=us&limit=2');
    expect(first.nextPage).toBeDefined();
    const token = first.nextPage as string;
    expect(token.length).toBeLessThanOrEqual(512);
    // Wrong search, malformed, forged, out of range, empty, too long.
    expect(await code(`q=b&marketplace=us&pageToken=${token}`)).toBe('invalid-page-token');
    expect(await code(`q=a&marketplace=uk&pageToken=${token}`)).toBe('invalid-page-token');
    expect(await code('q=a&pageToken=not-a-token')).toBe('invalid-page-token');
    expect(await code('q=a&pageToken=')).toBe('invalid-page-token');
    expect(await code(`q=a&pageToken=${'A'.repeat(513)}`)).toBe('invalid-page-token');
    expect(await code(`q=a&pageToken=${encodePageToken('a', 'us', 9999)}`)).toBe('invalid-page-token');
    expect(await code(`q=a&pageToken=${encodePageToken('a', 'us', 0)}`)).toBe('invalid-page-token');
    expect(await code(`q=a&pageToken=${Buffer.from('{"v":2}').toString('base64url')}`)).toBe('invalid-page-token');
    expect(() => decodePageToken('%%%', 'a', 'us', 5)).toThrow();
    expect(decodePageToken(encodePageToken('a', 'us', 2), 'a', 'us', 5)).toBe(2);
  });

  it('needs no sign-in and uses the standard error shape', async () => {
    const { url } = await start();
    const res = await get(url, '/v1/titles/nope');
    expect(res.status).toBe(404);
    expect(await res.json()).toMatchObject({ error: 'title-not-found' });
    expect((await fetch(`${url}/v1/titles`, { method: 'POST' })).status).toBe(405);
  });
});

describe('title details', () => {
  it('returns the metadata, chapters with digests, and no prices', async () => {
    const { url } = await start();
    const res = await get(url, '/v1/titles/alice-in-wonderland?marketplace=de');
    expect(res.status).toBe(200);
    const body = (await res.json()) as Record<string, unknown> & {
      chapters: { index: number; durationSeconds: number; audioSha256: string; audio: Record<string, { sizeBytes: number; sha256: string }> }[];
    };
    expect(body).toMatchObject({
      id: 'alice-in-wonderland',
      title: "Alice's Adventures in Wonderland",
      authors: ['Lewis Carroll'],
      language: 'en',
      series: { name: 'Alice', position: 1 },
      creditEligible: true,
      samplePath: '/v1/titles/alice-in-wonderland/sample',
      publicDomain: { authorDeathYear: 1898 },
    });
    expect(body.chapters).toHaveLength(3);
    const seedTitle = seed.titles.find((t) => t.id === 'alice-in-wonderland');
    if (!seedTitle) throw new Error('seed title missing');
    expect(body['durationSeconds']).toBe(titleDurationSeconds(seedTitle));
    body.chapters.forEach((c, i) => {
      expect(c.index).toBe(i + 1);
      expect(c.audioSha256).toMatch(/^[0-9a-f]{64}$/);
      expect(c.audioSha256).toBe(c.audio['standard']?.sha256);
      expect(c.audio['high']?.sizeBytes).toBeGreaterThan(c.audio['standard']?.sizeBytes ?? Infinity);
      expect(c.audio['standard']?.sha256).toBe(chapterInfo(seedTitle, i, 'standard').sha256);
    });
    expect(keysOf(body).filter((k) => /price|cost|amount|currency|money/i.test(k))).toEqual([]);
  });

  it('refuses a title that is not on sale in the named marketplace, and unknown titles', async () => {
    const { url } = await start();
    const res = await get(url, '/v1/titles/moby-dick?marketplace=uk');
    expect(res.status).toBe(404);
    expect(await res.json()).toMatchObject({ error: 'title-not-available' });
    expect((await get(url, '/v1/titles/moby-dick')).status).toBe(200);
    expect((await get(url, '/v1/titles/missing')).status).toBe(404);
  });

  it('carries no price-like key anywhere in the catalogue', async () => {
    const { url } = await start();
    for (const m of seed.marketplaces) {
      const body = await page(url, `marketplace=${m}&limit=50`);
      expect(keysOf(body).filter((k) => /price|cost|amount|currency|money/i.test(k))).toEqual([]);
    }
    expect(keysOf(seed.titles).filter((k) => /price|cost|amount|currency|money/i.test(k))).toEqual([]);
  });

  it('does not expose full chapter files', async () => {
    const { url } = await start();
    for (const path of [
      '/v1/titles/dracula/chapters/1',
      '/v1/titles/dracula/chapters/1/audio',
      '/v1/titles/dracula/files/1',
      '/v1/titles/dracula/download',
    ]) {
      expect((await get(url, path)).status, path).toBe(404);
    }
  });
});

describe('sample clip', () => {
  it('is served without sign-in as an unencrypted MP3 of at most 60 seconds', async () => {
    const { url } = await start();
    for (const t of seed.titles) {
      const res = await get(url, `/v1/titles/${t.id}/sample`);
      expect(res.status, t.id).toBe(200);
      expect(res.headers.get('content-type')).toBe('audio/mpeg');
      expect(res.headers.get('accept-ranges')).toBe('bytes');
      expect(res.headers.get('cache-control')).toBe('public, max-age=3600');
      const body = Buffer.from(await res.arrayBuffer());
      expect(Number(res.headers.get('content-length'))).toBe(body.length);
      expect(body.subarray(0, 3).toString()).toBe('ID3');
      expect(body.equals(sampleAudio(t))).toBe(true);
      expect(res.headers.get('etag')).toBe(`"${sha256Hex(body)}"`);
      const seconds = standardSeconds(body);
      expect(seconds).toBeGreaterThanOrEqual(10);
      expect(seconds).toBeLessThanOrEqual(60);
    }
  });

  it('is public even when a bogus bearer token is sent, and the same for every request', async () => {
    const { url } = await start();
    const a = Buffer.from(await (await get(url, '/v1/titles/dracula/sample')).arrayBuffer());
    const b = Buffer.from(await (await get(url, '/v1/titles/dracula/sample', { authorization: 'Bearer nope' })).arrayBuffer());
    expect(a.equals(b)).toBe(true);
    const other = Buffer.from(await (await get(url, '/v1/titles/moby-dick/sample')).arrayBuffer());
    expect(a.equals(other)).toBe(false);
  });

  it('serves single byte ranges, suffix ranges, 304 and 416', async () => {
    const { url } = await start();
    const path = '/v1/titles/dracula/sample';
    const full = Buffer.from(await (await get(url, path)).arrayBuffer());
    const mid = await get(url, path, { range: 'bytes=100-299' });
    expect(mid.status).toBe(206);
    expect(mid.headers.get('content-range')).toBe(`bytes 100-299/${full.length}`);
    expect(Buffer.from(await mid.arrayBuffer()).equals(full.subarray(100, 300))).toBe(true);
    const tail = await get(url, path, { range: 'bytes=-50' });
    expect(tail.status).toBe(206);
    expect(Buffer.from(await tail.arrayBuffer()).equals(full.subarray(full.length - 50))).toBe(true);
    const open = await get(url, path, { range: `bytes=${full.length - 10}-` });
    expect(open.status).toBe(206);
    expect((await open.arrayBuffer()).byteLength).toBe(10);
    const past = await get(url, path, { range: `bytes=${full.length}-` });
    expect(past.status).toBe(416);
    expect(past.headers.get('content-range')).toBe(`bytes */${full.length}`);
    expect(((await past.json()) as { error: string }).error).toBe('range-not-satisfiable');
    // A header the server does not understand is ignored (RFC 9110): full body.
    expect((await get(url, path, { range: 'items=1-2' })).status).toBe(200);
    expect((await get(url, path, { range: 'bytes=0-1,5-6' })).status).toBe(200);
    const etag = (await get(url, path)).headers.get('etag') ?? '';
    const cached = await get(url, path, { 'if-none-match': etag });
    expect(cached.status).toBe(304);
    expect((await cached.arrayBuffer()).byteLength).toBe(0);
    const head = await fetch(`${url}${path}`, { method: 'HEAD' });
    expect(head.status).toBe(200);
    expect(head.headers.get('content-length')).toBe(String(full.length));
  });

  it('serves a generated PNG cover', async () => {
    const { url } = await start();
    const res = await get(url, '/v1/titles/dracula/cover');
    expect(res.status).toBe(200);
    expect(res.headers.get('content-type')).toBe('image/png');
    const body = Buffer.from(await res.arrayBuffer());
    expect([...body.subarray(0, 8)]).toEqual([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
    expect(body.equals(coverImage(seed.titles[0] as never))).toBe(true);
    const other = Buffer.from(await (await get(url, '/v1/titles/moby-dick/cover')).arrayBuffer());
    expect(other.equals(body)).toBe(false);
    expect(body.length).toBeLessThan(20_000);
  });

  it('answers 404 for an unknown title and rejects query parameters', async () => {
    const { url } = await start();
    expect((await get(url, '/v1/titles/nope/sample')).status).toBe(404);
    expect((await get(url, '/v1/titles/dracula/sample?x=1')).status).toBe(400);
  });
});

describe('generated audio', () => {
  it('is byte-identical on regeneration, unique per file and tiny', () => {
    const hashes = new Set<string>();
    let total = 0;
    for (const t of seed.titles) {
      t.chapters.forEach((_c, i) => {
        for (const q of QUALITIES) {
          const a = chapterAudio(t, i, q);
          expect(chapterAudio(t, i, q).equals(a)).toBe(true);
          hashes.add(sha256Hex(a));
          total += a.length;
        }
      });
    }
    expect(hashes.size).toBe(seed.titles.reduce((n, t) => n + t.chapters.length, 0) * QUALITIES.length);
    expect(total).toBeLessThan(10 * 1024 * 1024);
  });

  it('has stable hashes (a change here means the generator changed)', () => {
    expect(sha256Hex(generateMp3('standard', 5, 'golden'))).toBe(GOLDEN.standard);
    expect(sha256Hex(generateMp3('high', 5, 'golden'))).toBe(GOLDEN.high);
  });

  it('has a high quality larger than the standard quality, with the chapter duration', () => {
    const t = seed.titles[0];
    if (!t) throw new Error('empty seed');
    const std = chapterAudio(t, 0, 'standard');
    const high = chapterAudio(t, 0, 'high');
    expect(high.length).toBeGreaterThan(std.length * 1.8);
    const seconds = t.chapters[0]?.durationSeconds ?? 0;
    expect(standardSeconds(std)).toBeGreaterThanOrEqual(seconds);
    expect(standardSeconds(std)).toBeLessThan(seconds + 0.03);
  });

  const ffmpeg = spawnSync('ffmpeg', ['-version']).status === 0;
  it.skipIf(!ffmpeg)('decodes cleanly with ffmpeg and has the stated duration', () => {
    const dir = mkdtempSync(join(tmpdir(), 'mock-store-audio-'));
    try {
      const t = seed.titles[0];
      if (!t) throw new Error('empty seed');
      for (const q of QUALITIES) {
        const file = join(dir, `${q}.mp3`);
        writeFileSync(file, chapterAudio(t, 0, q));
        const run = spawnSync('ffmpeg', ['-v', 'error', '-i', file, '-f', 'null', '-'], { encoding: 'utf8' });
        expect(run.status, run.stderr).toBe(0);
        expect(run.stderr).toBe('');
      }
    } finally {
      rmSync(dir, { recursive: true, force: true });
    }
  });
});

describe('reset', () => {
  it('restores the catalogue after state is changed', async () => {
    const { app, url } = await start({ controlToken: TOKEN });
    const before = await page(url, 'marketplace=us&limit=50');
    app.service.store.state.titles.length = 0;
    expect((await page(url, 'marketplace=us')).total).toBe(0);
    const res = await fetch(`${url}/admin/reset`, { method: 'POST', headers: { 'x-control-token': TOKEN } });
    expect(res.status).toBe(200);
    expect(await page(url, 'marketplace=us&limit=50')).toEqual(before);
  });
});

const GOLDEN = {
  standard: 'e48f61662e7f988c0c443032070619e06c8076e53e0d4183769f17cd7db775c2',
  high: '80f17f27dac3f51e270f32a54a87ef12ba7a64532a66940d6cdd3ad4ac41a8cf',
};
