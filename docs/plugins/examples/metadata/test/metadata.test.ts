// Tests of the worked example, run in the SDK harness with the recorded fixtures. The plugin is bundled as
// `golpo-plugin build` does it, without writing a file, and the network is never used.
import { readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeAll, describe, expect, it } from 'vitest';
import { type HarnessEngine, MockClock, MockHost, PluginFault, bundlePlugin } from '@golpoaudio/plugin-sdk';

const DIR = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const MANIFEST = JSON.parse(readFileSync(join(DIR, 'manifest.json'), 'utf8')) as { permissions: { network: string[] } };
const HOUR = 3_600_000;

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

interface Candidate {
  id: string;
  title: string;
  authors: string[];
  confidence: number;
  [field: string]: unknown;
}

async function session() {
  const clock = new MockClock();
  const host = new MockHost({ manifest: MANIFEST, clock, fixturesDir: join(DIR, 'fixtures') });
  const engine = await host.load(bundle, { entryPoints: ['lookupMetadata'] });
  open.push(engine);
  return {
    clock,
    lookup: (query: object) => engine.call('lookupMetadata', [query]) as Promise<Candidate[]>,
    urls: () => host.calls.filter((c) => c.member === 'fetch').map((c) => String(c.args[0])),
  };
}

/** What a call threw: the plugin's own error, as the host sees it. */
async function thrown(call: Promise<unknown>) {
  const error = await call.then(
    () => undefined,
    (e: unknown) => e,
  );
  expect(error).toBeInstanceOf(PluginFault);
  return (error as PluginFault).thrown;
}

const DRACULA = { title: 'Dracula', authors: ['Bram Stoker'] };

describe('the ISBN path', () => {
  it('returns the edition with confidence 1, the authors of the query and a cover address', async () => {
    const s = await session();
    expect(await s.lookup({ ...DRACULA, isbn: '9780141439846' })).toEqual([
      {
        id: 'OL1M',
        title: 'Dracula',
        authors: ['Bram Stoker'],
        availability: 'free',
        confidence: 1,
        description: 'Count Dracula leaves Transylvania for England.',
        publisher: 'Penguin Classics',
        releaseDate: '2003',
        language: 'en',
        coverUrl: 'https://covers.example.org/b/id/12345-L.jpg',
      },
    ]);
    expect(s.urls()).toEqual(['https://catalogue.example.org/isbn/9780141439846.json', 'https://catalogue.example.org/works/OL2W.json']);
  });

  it('accepts hyphens and spaces in the ISBN', async () => {
    const s = await session();
    expect((await s.lookup({ ...DRACULA, isbn: '978-0-14 143984-6' }))[0]?.confidence).toBe(1);
  });

  it('falls back to the text search when the catalogue has no such edition', async () => {
    const s = await session();
    const found = await s.lookup({ ...DRACULA, isbn: '9780306406157' });
    expect(found.length).toBeGreaterThan(1);
    expect(found.every((c) => c.confidence < 1)).toBe(true);
    expect(s.urls()).toHaveLength(2);
  });

  it('does not send an ISBN with a wrong check digit, and does not send any ISBN to the text search', async () => {
    const s = await session();
    await s.lookup({ ...DRACULA, isbn: '9780141439847', asin: 'B000FC1PJ0' });
    expect(s.urls()).toHaveLength(1);
    expect(s.urls()[0]).toMatch(/^https:\/\/catalogue\.example\.org\/search\.json\?title=Dracula&author=Bram%20Stoker&limit=10&fields=/);
    expect(s.urls()[0]).not.toMatch(/9780141439847|B000FC1PJ0/);
  });
});

describe('the text path', () => {
  it('orders by confidence, keeps it below 1 and drops a repeated id', async () => {
    const s = await session();
    const found = await s.lookup(DRACULA);
    expect(found.map((c) => c.id)).toEqual(['OL2W', 'OL4W', 'OL3W']);
    expect(found[0]?.confidence).toBe(0.95);
    expect(found[1]?.confidence).toBeCloseTo(0.7);
    expect(found[2]?.confidence).toBeCloseTo(0.7 * (1 - 8 / 15) + 0.3);
  });

  it('leaves out the fields a record does not have', async () => {
    const s = await session();
    const [best, bare, guest] = await s.lookup(DRACULA);
    expect(best).toMatchObject({ publisher: 'Penguin Classics', releaseDate: '1897', language: 'en', coverUrl: 'https://covers.example.org/b/id/12345-L.jpg' });
    expect(Object.keys(bare ?? {}).sort()).toEqual(['authors', 'availability', 'confidence', 'id', 'releaseDate', 'title']);
    expect(Object.keys(guest ?? {}).sort()).toEqual(['authors', 'availability', 'confidence', 'id', 'title']);
  });

  it('gives no evidence of the author when the query has none', async () => {
    const s = await session();
    const [only] = await s.lookup({ title: 'Dracula', authors: [] });
    expect(only?.confidence).toBeCloseTo(0.7);
    expect(s.urls()[0]).not.toContain('author=');
  });
});

describe('failures and the cache', () => {
  it('reports a 429 as rate-limited with the Retry-After seconds', async () => {
    const s = await session();
    expect(await thrown(s.lookup({ title: 'Busy', authors: ['Ann Author'] }))).toMatchObject({ code: 'rate-limited', retryAfterSeconds: 30 });
  });

  it('reports a 5xx as network with the status in the message and no reason', async () => {
    const s = await session();
    const error = await thrown(s.lookup({ title: 'Broken', authors: ['Ann Author'] }));
    expect(error).toMatchObject({ code: 'network', message: expect.stringContaining('500') });
    expect(error?.reason).toBeUndefined();
  });

  it('lets the offline failure of the host pass through', async () => {
    const s = await session();
    expect(await thrown(s.lookup({ title: 'Offline', authors: ['Ann Author'] }))).toMatchObject({ code: 'network', reason: 'offline' });
  });

  it('answers a repeat from the cache for 24 hours, then asks again', async () => {
    const s = await session();
    const first = await s.lookup(DRACULA);
    s.clock.advance(2 * HOUR);
    expect(await s.lookup(DRACULA)).toEqual(first);
    expect(s.urls()).toHaveLength(1);
    s.clock.advance(23 * HOUR);
    await s.lookup(DRACULA);
    expect(s.urls()).toHaveLength(2);
  });

  it('does not cache an answer it could not use', async () => {
    const s = await session();
    await thrown(s.lookup({ title: 'Broken', authors: ['Ann Author'] }));
    await thrown(s.lookup({ title: 'Broken', authors: ['Ann Author'] }));
    expect(s.urls()).toHaveLength(2);
  });
});
