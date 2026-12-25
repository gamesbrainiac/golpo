// Tests of the worked example, run in the SDK harness with the recorded fixtures. The plugin is bundled as
// `golpo-plugin build` does it, without writing a file, and the network is never used.
import { readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeAll, describe, expect, it } from 'vitest';
import { type Fixture, type HarnessEngine, MockHost, PluginFault, bundlePlugin, parseFixtureFile } from '@golpoaudio/plugin-sdk';

const DIR = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const MANIFEST = JSON.parse(readFileSync(join(DIR, 'manifest.json'), 'utf8')) as { permissions: { network: string[] } };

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

/** A plugin loaded with the recorded fixtures, or with `inline` fixtures. */
async function session(inline?: Fixture[]) {
  const host = new MockHost({ manifest: MANIFEST, ...(inline === undefined ? { fixturesDir: join(DIR, 'fixtures') } : { fixtures: inline }) });
  const engine = await host.load(bundle, { entryPoints: ['search', 'getDetails'] });
  open.push(engine);
  return {
    search: (query: { text: string; author?: string }, page: string | null = null) => engine.call('search', [query, page]) as Promise<{ items: { id: string }[]; nextPage?: string }>,
    details: (id: string) => engine.call('getDetails', [id]) as Promise<{ id: string; description?: string }>,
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

const answer = (url: string, status: number, headers: Record<string, string> = {}): Fixture[] =>
  parseFixtureFile(JSON.stringify({ format: 1, fixtures: [{ request: { method: 'GET', url }, response: { status, headers, body: 'busy' } }] }), 'inline');

describe('search', () => {
  it('maps a store book to an item and names the next page', async () => {
    const s = await session();
    const page = await s.search({ text: 'dune' });
    expect(page.items).toEqual([
      {
        id: 'dune',
        title: 'Dune',
        authors: ['Frank Herbert'],
        narrators: ['Scott Brick', 'Orlagh Cassidy'],
        durationSeconds: 78900,
        coverUrl: 'https://covers.example.org/dune.jpg',
        availability: 'free',
      },
      {
        id: 'dune-messiah',
        title: 'Dune Messiah',
        authors: ['Frank Herbert'],
        narrators: null,
        durationSeconds: 40000,
        coverUrl: null,
        availability: { credits: 2 },
      },
    ]);
    expect(page.nextPage).toBe('2');
  });

  it('asks for the page a token names and ends paging on the last page', async () => {
    const s = await session();
    const second = await s.search({ text: 'dune' }, '2');
    expect(second.items.map((i) => i.id)).toEqual(['children-of-dune']);
    const last = await s.search({ text: 'dune' }, '3');
    expect(last.items).toEqual([]);
    expect(last.nextPage).toBeUndefined();
    expect(s.urls()).toEqual(['https://books.example.org/search?q=dune&page=2', 'https://books.example.org/search?q=dune&page=3']);
  });

  it('sends the author the user filled in', async () => {
    const s = await session();
    await s.search({ text: 'dune', author: 'Frank Herbert' });
    expect(s.urls()).toEqual(['https://books.example.org/search?q=dune&page=1&author=Frank%20Herbert']);
  });

  it('refuses a token it did not make, without a request', async () => {
    const s = await session();
    expect((await thrown(s.search({ text: 'dune' }, '../admin')))?.code).toBe('network');
    expect(s.urls()).toEqual([]);
  });
});

describe('failures', () => {
  it('reports a 429 as rate-limited with the Retry-After seconds', async () => {
    const s = await session();
    expect(await thrown(s.search({ text: 'busy' }))).toMatchObject({ code: 'rate-limited', retryAfterSeconds: 30 });
  });

  it('waits 60 seconds when a 503 names no Retry-After', async () => {
    const s = await session(answer('https://books.example.org/search?q=slow&page=1', 503));
    expect(await thrown(s.search({ text: 'slow' }))).toMatchObject({ code: 'rate-limited', retryAfterSeconds: 60 });
  });

  it('reports any other failed answer as network, with the status in the message', async () => {
    const s = await session(answer('https://books.example.org/search?q=broken&page=1', 500));
    expect(await thrown(s.search({ text: 'broken' }))).toMatchObject({ code: 'network', message: expect.stringContaining('HTTP 500') });
  });
});

describe('getDetails', () => {
  it('returns the id that was asked for, with the details fields', async () => {
    const s = await session();
    expect(await s.details('dune')).toMatchObject({ id: 'dune', description: 'A desert planet, a spice and a prophecy.', language: 'en', releaseDate: '1965' });
  });

  it('reports a book the store no longer lists as not-entitled with the reason not-found', async () => {
    const s = await session();
    expect(await thrown(s.details('gone'))).toMatchObject({ code: 'not-entitled', reason: 'not-found' });
  });
});
