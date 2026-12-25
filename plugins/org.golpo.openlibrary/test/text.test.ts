// Title and author lookup of the Open Library plugin (REF-304), run in the SDK's MockHost with the recorded fixtures: no network.
import { readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeAll, describe, expect, it } from 'vitest';
import { bundlePlugin, type HarnessEngine, MockHost, parseFixtureFile } from '@golpoaudio/plugin-sdk';
import { similarity, textConfidence } from '../src/text.js';

const DIR = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const MANIFEST = JSON.parse(readFileSync(join(DIR, 'manifest.json'), 'utf8'));
const FIELDS = 'key,title,author_name,first_publish_year,cover_i,language,publisher,isbn';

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

async function run(host: MockHost, query: object) {
  const engine = await host.load(bundle, { entryPoints: ['lookupMetadata'] });
  open.push(engine);
  return (await engine.call('lookupMetadata', [query])) as any[];
}
const recorded = () => new MockHost({ manifest: MANIFEST, fixturesDir: join(DIR, 'fixtures') });
const fetched = (host: MockHost) => host.calls.filter((c) => c.member === 'fetch').map((c) => String(c.args[0]));

function inline(title: string, docs: object[], author = 'A Writer') {
  const url = `https://openlibrary.org/search.json?title=${encodeURIComponent(title)}&author=${encodeURIComponent(author)}&limit=10&fields=${FIELDS}`;
  return new MockHost({
    manifest: MANIFEST,
    fixtures: parseFixtureFile(
      JSON.stringify({ format: 1, fixtures: [{ request: { method: 'GET', url }, response: { status: 200, headers: { 'content-type': 'application/json' }, body: { json: { docs } } } }] }),
      'inline',
    ),
  });
}

describe('similarity and confidence', () => {
  it('ignores case, punctuation and accents', () => {
    expect(similarity('Dracula!', 'dracula')).toBe(1);
    expect(similarity('Drácula', 'Dracula')).toBe(1);
  });
  it('is the normalised Levenshtein ratio', () => {
    expect(similarity('abcd', 'abxd')).toBe(0.75);
    expect(similarity('', '')).toBe(1);
    expect(similarity('abc', 'xyz')).toBe(0);
  });
  it('weights 0.7 title and 0.3 author, clamped to 0.95', () => {
    const q = { title: 'abcd', authors: ['wxyz'] };
    expect(textConfidence(q, 'abxd', ['wxyz'])).toBeCloseTo(0.7 * 0.75 + 0.3, 12);
    expect(textConfidence(q, 'abcd', ['wxyz'])).toBe(0.95);
    expect(textConfidence({ title: 'abcd', authors: [] }, 'abcd', ['wxyz'])).toBeCloseTo(0.7, 12);
  });
});

describe('lookupMetadata by title and author', () => {
  it('ranks the exact match first, best first, at most 10', async () => {
    const host = recorded();
    const result = await run(host, { title: 'Dracula', authors: ['Bram Stoker'] });
    expect(fetched(host)).toEqual([
      `https://openlibrary.org/search.json?title=Dracula&author=Bram%20Stoker&limit=10&fields=${FIELDS}`,
    ]);
    expect(result.length).toBeGreaterThan(1);
    expect(result.length).toBeLessThanOrEqual(10);
    expect(result[0]).toMatchObject({ id: 'OL85892W', title: 'Dracula', authors: ['Bram Stoker'], confidence: 0.95 });
    const scores = result.map((c) => c.confidence);
    expect(scores).toEqual([...scores].sort((a, b) => b - a));
    expect(scores.every((s) => s <= 0.95)).toBe(true);
  });

  it('is an empty list when nothing is found', async () => {
    expect(await run(recorded(), { title: 'zzz-no-such-book', authors: ['Nobody Atall'] })).toEqual([]);
  });

  it('gives the same list for the same response', async () => {
    const q = { title: 'Dracula', authors: ['Bram Stoker'] };
    expect(await run(recorded(), q)).toEqual(await run(recorded(), q));
  });

  it('caps at 10 and keeps the response order for equal confidence', async () => {
    const docs = Array.from({ length: 14 }, (_, i) => ({ key: `/works/OL${i}W`, title: 'Same', author_name: ['A Writer'] }));
    const result = await run(inline('Same', docs), { title: 'Same', authors: ['A Writer'] });
    expect(result.map((c) => c.id)).toEqual(Array.from({ length: 10 }, (_, i) => `OL${i}W`));
  });

  it('skips records without key or title and repeated keys', async () => {
    const docs = [{ title: 'No key' }, { key: '/works/OL1W' }, { key: '/works/OL2W', title: 'Same' }, { key: '/works/OL2W', title: 'Same' }];
    const result = await run(inline('Same', docs), { title: 'Same', authors: ['A Writer'] });
    expect(result.map((c) => c.id)).toEqual(['OL2W']);
  });

  it('never sends the isbn, only the title and first author', async () => {
    const host = recorded();
    await run(host, { title: 'Dracula', authors: ['Bram Stoker', 'Other'], isbn: '9780141439847' });
    expect(fetched(host)).toHaveLength(1);
    expect(fetched(host)[0]).not.toContain('9780141439847');
    expect(fetched(host)[0]).not.toContain('Other');
  });
});
