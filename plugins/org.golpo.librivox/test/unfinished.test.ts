// An unfinished LibriVox recording (the catalogue names no archive item): left out of search, refused by details and
// download with a plain reason. The records are HAND-BUILT from the shape the plugin already reads (a book record
// whose `url_iarchive` is empty or absent); no live catalogue answer was recorded. No network.
import { readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeAll, describe, expect, it } from 'vitest';
import { bundlePlugin, type Fixture, type HarnessEngine, MockHost, parseFixtureFile, PluginFault } from '@golpoaudio/plugin-sdk';

const DIR = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const MANIFEST = JSON.parse(readFileSync(join(DIR, 'manifest.json'), 'utf8')) as { permissions: { network: string[] } };
const FEED = 'https://librivox.org/api/feed/audiobooks?format=json&extended=1';
const PLAIN = 'This recording is not finished on LibriVox yet';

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

const finished = { id: '100', title: 'Pride and Prejudice (finished)', url_iarchive: 'https://archive.org/details/pride_done_librivox', authors: [] };
const unfinished = { id: '200', title: 'Pride and Prejudice (in progress)', url_iarchive: '', authors: [] };
const nullLink = { id: '250', title: 'Pride and Prejudice (null link)', url_iarchive: null, authors: [] };
const noField = { id: '300', title: 'Pride and Prejudice (no field)', authors: [] };

function fixtures(entries: Array<[string, unknown]>): Fixture[] {
  const list = entries.map(([url, body]) => ({
    request: { method: 'GET', url },
    response: { status: 200, headers: { 'content-type': 'application/json' }, body: { json: body } },
  }));
  return parseFixtureFile(JSON.stringify({ format: 1, fixtures: list }), 'inline');
}

async function load(entries: Array<[string, unknown]>) {
  const host = new MockHost({ manifest: MANIFEST, fixtures: fixtures(entries) });
  const engine = await host.load(bundle, { entryPoints: ['search', 'getDetails', 'getDownload'] });
  open.push(engine);
  return { host, engine };
}

const failure = async (promise: Promise<unknown>): Promise<PluginFault> => {
  const error = await promise.then(
    () => undefined,
    (e: unknown) => e,
  );
  expect(error).toBeInstanceOf(PluginFault);
  return error as PluginFault;
};

describe('an unfinished recording', () => {
  it('is left out of search results (empty or null link) and the finished one stays', async () => {
    const archive = 'https://archive.org/advancedsearch.php?q=collection%3Alibrivoxaudio%20AND%20%28title%3A%22pride%22%20OR%20creator%3A%22pride%22%29&fl%5B%5D=call_number&fl%5B%5D=title&fl%5B%5D=creator&sort%5B%5D=downloads+desc&rows=20&output=json';
    const { engine } = await load([
      [`${FEED}&limit=20&title=%5Epride`, { books: [finished, unfinished, nullLink] }],
      [archive, { response: { numFound: 0, start: 0, docs: [] } }],
    ]);
    const page: any = await engine.call('search', [{ text: 'pride' }, null]);
    expect(page.items.map((i: { id: string }) => i.id)).toEqual(['100']);
    expect(page.nextPage ?? null).toBeNull();
  });

  it('is refused by details with a plain reason', async () => {
    const { engine } = await load([[`${FEED}&id=200`, { books: [unfinished] }]]);
    const fault = await failure(engine.call('getDetails', ['200']));
    expect(fault.thrown?.code).toBe('not-entitled');
    expect(fault.thrown?.reason).toBe('not-found');
    expect(fault.message).toContain(PLAIN);
  });

  it('is refused by download with a plain reason (link empty or missing), without asking the archive', async () => {
    const { host, engine } = await load([[`${FEED}&id=300`, { books: [noField] }]]);
    const fault = await failure(engine.call('getDownload', ['300']));
    expect(fault.thrown?.code).toBe('not-entitled');
    expect(fault.message).toContain(PLAIN);
    expect(fault.message).not.toContain('incomplete recording');
    const urls = host.calls.filter((c) => c.member === 'fetch').map((c) => String(c.args[0]));
    expect(urls.some((u) => u.includes('archive.org'))).toBe(false);
  });
});
