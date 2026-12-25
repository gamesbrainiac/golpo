// 429/503 mapping, the 2-request cap, error mapping and the 24 hour LRU cache of the Open Library plugin (REF-306),
// run in the SDK's MockHost with its controllable clock. Fixtures: the synthetic-errors.json and synthetic-cached.json
// files plus inline answers; no network.
import { readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeAll, describe, expect, it } from 'vitest';
import { bundlePlugin, type Fixture, type HarnessEngine, MockClock, MockHost, parseFixtureFile, PluginFault } from '@golpoaudio/plugin-sdk';

const DIR = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const MANIFEST = JSON.parse(readFileSync(join(DIR, 'manifest.json'), 'utf8')) as { permissions: { network: string[] } };
const FIELDS = 'key,title,author_name,first_publish_year,cover_i,language,publisher,isbn';
const HOUR = 3_600_000;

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

const searchUrl = (title: string, author = 'Test Author') => `https://openlibrary.org/search.json?title=${encodeURIComponent(title)}&author=${encodeURIComponent(author)}&limit=10&fields=${FIELDS}`;
const docs = (n: number, from = 1) => Array.from({ length: n }, (_, i) => ({ key: `/works/OL${from + i}W`, title: `Book ${from + i}`, author_name: ['Test Author'] }));

function answer(url: string, status: number, body: string | { json: unknown }, headers: Record<string, string> = {}): Fixture[] {
  return parseFixtureFile(
    JSON.stringify({ format: 1, fixtures: [{ request: { method: 'GET', url }, response: { status, headers: { 'content-type': 'application/json', ...headers }, body } }] }),
    'inline',
  );
}

async function session(inline?: Fixture[]) {
  const clock = new MockClock();
  const host = new MockHost({ manifest: MANIFEST, clock, ...(inline === undefined ? { fixturesDir: join(DIR, 'fixtures') } : { fixtures: inline }) });
  const engine = await host.load(bundle, { entryPoints: ['lookupMetadata'] });
  open.push(engine);
  const lookup = async (query: object) => (await engine.call('lookupMetadata', [query])) as any[];
  return {
    host,
    clock,
    urls: () => host.calls.filter((c) => c.member === 'fetch').map((c) => String(c.args[0])),
    lookup,
    byTitle: (title: string) => lookup({ title, authors: ['Test Author'] }),
  };
}

async function thrown(promise: Promise<unknown>): Promise<{ code?: string; reason?: string; retryAfterSeconds?: number; message?: string }> {
  const error = await promise.then(
    () => undefined,
    (e: unknown) => e,
  );
  expect(error).toBeInstanceOf(PluginFault);
  return (error as PluginFault).thrown ?? { code: (error as PluginFault).code };
}

describe('429', () => {
  it('maps the 429 with Retry-After 120', async () => {
    const s = await session();
    expect(await thrown(s.byTitle('Synthetic Rate Limited 120'))).toMatchObject({ code: 'rate-limited', retryAfterSeconds: 120 });
  });

  it('defaults to 60 seconds when a 429 has no Retry-After', async () => {
    const s = await session(answer(searchUrl('Slow'), 429, 'busy'));
    expect(await thrown(s.byTitle('Slow'))).toMatchObject({ code: 'rate-limited', retryAfterSeconds: 60 });
  });

  it('honours Retry-After, reads an HTTP date, and falls back to 60 for nonsense', async () => {
    const s = await session(answer(searchUrl('Slow'), 429, 'busy', { 'retry-after': '7' }));
    expect(await thrown(s.byTitle('Slow'))).toMatchObject({ code: 'rate-limited', retryAfterSeconds: 7 });
    const date = new Date(Date.UTC(2026, 0, 1, 0, 2, 0)).toUTCString();
    const t = await session(answer(searchUrl('Slow'), 429, 'x', { 'retry-after': date }));
    expect((await thrown(t.byTitle('Slow'))).retryAfterSeconds).toBe(120);
    const u = await session(answer(searchUrl('Slow'), 429, 'x', { 'retry-after': 'soon' }));
    expect((await thrown(u.byTitle('Slow'))).retryAfterSeconds).toBe(60);
  });

  it('does not cache a 429, so a later call asks again', async () => {
    const s = await session(answer(searchUrl('Slow'), 429, 'x', { 'retry-after': '5' }));
    await thrown(s.byTitle('Slow'));
    await thrown(s.byTitle('Slow'));
    expect(s.urls()).toHaveLength(2);
  });
});

describe('error mapping', () => {
  it('maps the 503 fixture and every other 5xx to network with no reason', async () => {
    const s = await session();
    const fixture = await thrown(s.byTitle('Synthetic Server Error'));
    expect(fixture.code).toBe('network');
    expect(fixture.reason).toBeUndefined();
    expect(fixture.message).toContain('503');
    for (const status of [500, 502, 504]) {
      const t = await session(answer(searchUrl('Bad'), status, { json: { error: 'x' } }));
      const error = await thrown(t.byTitle('Bad'));
      expect(error.code).toBe('network');
      expect(error.reason).toBeUndefined();
      expect(error.message).toContain(String(status));
    }
  });

  it.each([
    ['an HTML page', 'text/html', '<html>oops</html>'],
    ['JSON without docs', 'application/json', '{"numFound":1}'],
    ['a JSON array', 'application/json', '[]'],
    ['a truncated body', 'application/json', '{"docs":['],
  ])('maps %s with status 200 to network, never plugin-fault', async (_n, type, body) => {
    const s = await session(answer(searchUrl('Odd'), 200, body, { 'content-type': type }));
    const error = await thrown(s.byTitle('Odd'));
    expect(error.code).toBe('network');
    expect(error.reason).toBeUndefined();
    await thrown(s.byTitle('Odd'));
    expect(s.urls()).toHaveLength(2); // the bad page was not cached
  });

  it('keeps an empty list an empty result', async () => {
    const s = await session(answer(searchUrl('None'), 200, { json: { numFound: 0, docs: [] } }));
    expect(await s.byTitle('None')).toEqual([]);
  });

  it('maps a bad edition body on the ISBN path to network', async () => {
    const s = await session(answer('https://openlibrary.org/isbn/9780000000019.json', 200, 'not json'));
    expect(await thrown(s.lookup({ title: 'T', authors: [], isbn: '9780000000019' }))).toMatchObject({ code: 'network' });
  });

  it('lets a transport failure propagate as the host made it', async () => {
    const s = await session();
    expect(await thrown(s.byTitle('Synthetic Uncached Offline'))).toMatchObject({ code: 'network', reason: 'offline' });
  });
});

describe('the per-call request cap', () => {
  it('sends 2 requests for an ISBN lookup (edition, work) and 2 when the edition is unknown (edition, search)', async () => {
    const s = await session();
    const [c] = await s.lookup({ title: 'Synthetic Description Object', authors: ['Test Author'], isbn: '9780000000019' });
    expect(c.description).toBeDefined();
    expect(s.urls()).toHaveLength(2);
    const t = await session(answer('https://openlibrary.org/isbn/9780000000019.json', 404, 'no'));
    await t.lookup({ title: 'Nothing', authors: ['Test Author'], isbn: '9780000000019' }).catch(() => undefined);
    expect(t.urls().length).toBeLessThanOrEqual(2);
  });

  it('never sends a third request in one call', async () => {
    // An edition that is a valid object without a title, then a search: still 2.
    const s = await session([
      ...answer('https://openlibrary.org/isbn/9780000000019.json', 200, { json: { key: '/books/OL1M' } }),
      ...answer(searchUrl('Nothing'), 200, { json: { docs: docs(2) } }),
    ]);
    expect(await s.lookup({ title: 'Nothing', authors: ['Test Author'], isbn: '9780000000019' })).toHaveLength(2);
    expect(s.urls()).toHaveLength(2);
  });
});

describe('a failed work request', () => {
  const edition = { key: '/books/OL1M', title: 'Edition', works: [{ key: '/works/OL1W' }], publishers: ['P'] };
  const q = { title: 'Edition', authors: ['Test Author'], isbn: '9780000000019' };
  const editionFixture = () => answer('https://openlibrary.org/isbn/9780000000019.json', 200, { json: edition });

  it.each([429, 500, 404])('still returns the candidate without a description when the work answers %i, and caches only the edition', async (status) => {
    const s = await session([...editionFixture(), ...answer('https://openlibrary.org/works/OL1W.json', status, 'x')]);
    const [c] = await s.lookup(q);
    expect(c).toMatchObject({ id: 'OL1M', title: 'Edition', confidence: 1, publisher: 'P' });
    expect(c).not.toHaveProperty('description');
    expect(s.urls()).toHaveLength(2);
    await s.lookup(q);
    expect(s.urls()).toHaveLength(3); // the edition came from the cache, the work was asked again
  });

  it('does not cache an unparseable work record', async () => {
    const s = await session([...editionFixture(), ...answer('https://openlibrary.org/works/OL1W.json', 200, '<html>')]);
    await s.lookup(q);
    await s.lookup(q);
    expect(s.urls().filter((u) => u.includes('/works/'))).toHaveLength(2);
  });

  it('serves a cached ISBN lookup offline, description included', async () => {
    const s = await session([...editionFixture(), ...answer('https://openlibrary.org/works/OL1W.json', 200, { json: { description: 'D.' } })]);
    const first = await s.lookup(q);
    s.clock.advance(2 * HOUR);
    expect(await s.lookup(q)).toEqual(first);
    expect(first[0].description).toBe('D.');
    expect(s.urls()).toHaveLength(2);
  });
});

describe('the 24 hour cache', () => {
  it('returns the cached candidates 2 hours later with the device offline', async () => {
    const s = await session();
    const first = await s.byTitle('Synthetic Cached Lookup');
    expect(first.length).toBeGreaterThan(0);
    s.clock.advance(2 * HOUR);
    expect(await s.byTitle('Synthetic Cached Lookup')).toEqual(first);
    expect(s.urls()).toHaveLength(1);
  });

  it('asks again at 24 hours and then reports offline', async () => {
    const s = await session();
    await s.byTitle('Synthetic Cached Lookup');
    s.clock.advance(24 * HOUR - 1);
    await s.byTitle('Synthetic Cached Lookup');
    expect(s.urls()).toHaveLength(1);
    s.clock.advance(1);
    expect(await thrown(s.byTitle('Synthetic Cached Lookup'))).toMatchObject({ code: 'network', reason: 'offline' });
    expect(s.urls()).toHaveLength(2);
  });

  it('rejects with network reason offline when nothing is cached', async () => {
    const s = await session();
    expect(await thrown(s.byTitle('Synthetic Uncached Offline'))).toMatchObject({ code: 'network', reason: 'offline' });
  });

  it('keys the cache by request URL: the same title with another author asks again', async () => {
    const s = await session([...answer(searchUrl('A', 'One'), 200, { json: { docs: docs(1) } }), ...answer(searchUrl('A', 'Two'), 200, { json: { docs: docs(1) } })]);
    await s.lookup({ title: 'A', authors: ['One'] });
    await s.lookup({ title: 'A', authors: ['Two'] });
    expect(s.urls()).toHaveLength(2);
  });

  it('keeps only the request in its keys: authors after the first are not stored', async () => {
    const s = await session(answer(searchUrl('A'), 200, { json: { docs: docs(1) } }));
    await s.lookup({ title: 'A', authors: ['Test Author', 'Secret Second Author'] });
    const keys = (await s.host.storage.keys()) as string[];
    let all = keys.join('\n');
    for (const k of keys) all += JSON.stringify(await s.host.storage.get(k));
    expect(all).not.toContain('Secret Second Author');
  });

  it('does not serve an entry from the future (the device clock went back)', async () => {
    const s = await session(answer(searchUrl('A'), 200, { json: { docs: docs(1) } }));
    await s.byTitle('A');
    s.clock.set(Date.UTC(2025, 0, 1));
    await s.byTitle('A');
    expect(s.urls()).toHaveLength(2);
  });

  it('evicts the least recently used entry, within the entry and byte limits', async () => {
    const fixtures = Array.from({ length: 230 }, (_, i) => answer(searchUrl(`q${i}`), 200, { json: { docs: docs(1, i + 1) } })).flat();
    const s = await session(fixtures);
    const next = async (i: number) => {
      s.clock.advance(1000); // use order is by time
      await s.byTitle(`q${i}`);
    };
    for (let i = 0; i < 200; i += 1) await next(i);
    await next(0); // q0 is used again, so q1 is now the least recently used
    for (let i = 200; i < 205; i += 1) await next(i);
    const keys = ((await s.host.storage.keys()) as string[]).filter((k) => k.startsWith('ol1.c.'));
    expect(keys.length).toBeLessThanOrEqual(200);
    const before = s.urls().length;
    await next(0);
    expect(s.urls()).toHaveLength(before); // kept
    await next(1);
    expect(s.urls()).toHaveLength(before + 1); // evicted
  });

  it('stays within the storage quota with large answers', async () => {
    const big = (i: number) => ({ docs: docs(10, i * 10 + 1).map((d) => ({ ...d, title: 'x'.repeat(3000) })) });
    const s = await session(Array.from({ length: 60 }, (_, i) => answer(searchUrl(`b${i}`), 200, { json: big(i) })).flat());
    for (let i = 0; i < 60; i += 1) await s.byTitle(`b${i}`);
    let bytes = 0;
    for (const k of (await s.host.storage.keys()) as string[]) bytes += JSON.stringify(await s.host.storage.get(k)).length;
    expect(bytes).toBeLessThan(1024 * 1024);
  });
});
