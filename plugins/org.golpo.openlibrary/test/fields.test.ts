// Candidate fields of the Open Library plugin (REF-305), run in the SDK's MockHost with the fixtures: no network.
import { readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeAll, describe, expect, it } from 'vitest';
import { bundlePlugin, type HarnessEngine, MockHost } from '@golpoaudio/plugin-sdk';
import { coverUrl, descriptionText, languageTag, releaseDate } from '../src/fields.js';

const DIR = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const MANIFEST = JSON.parse(readFileSync(join(DIR, 'manifest.json'), 'utf8'));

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

async function lookup(query: object) {
  const host = new MockHost({ manifest: MANIFEST, fixturesDir: join(DIR, 'fixtures') });
  const engine = await host.load(bundle, { entryPoints: ['lookupMetadata'] });
  open.push(engine);
  const result = (await engine.call('lookupMetadata', [query])) as any[];
  const urls = host.calls.filter((c) => c.member === 'fetch').map((c) => String(c.args[0]));
  return { result, urls };
}

describe('description', () => {
  it('takes the value of an object description (ISBN path, work record)', async () => {
    const { result, urls } = await lookup({ title: 'Synthetic Description Object', authors: ['Test Author'], isbn: '9780000000019' });
    expect(result[0].description).toBe('A synthetic description given as an object with a value field.');
    expect(result[0].confidence).toBe(1);
    expect(urls).toHaveLength(2);
  });

  it('reads the recorded work description and maps the edition fields', async () => {
    const { result } = await lookup({ title: 'Dracula', authors: ['Bram Stoker'], isbn: '978-0-14-143984-6' });
    expect(result[0]).toMatchObject({ publisher: 'Penguin Books', releaseDate: '2003', language: 'en', coverUrl: 'https://covers.openlibrary.org/b/id/10541361-L.jpg' });
    expect(result[0].description).toMatch(/^In the story, a couple/);
  });

  it.each([
    ['plain text', 'Text.', 'Text.'],
    ['object', { type: '/type/text', value: ' Obj. ' }, 'Obj.'],
    ['empty', '  ', undefined],
    ['object without value', { type: '/type/text' }, undefined],
    ['number', 5, undefined],
    ['null', null, undefined],
  ])('descriptionText: %s', (_n, raw, expected) => {
    expect(descriptionText(raw)).toBe(expected);
  });

  it('cuts a description to 10000 code points', () => {
    expect(Array.from(descriptionText('😀'.repeat(10001))!)).toHaveLength(10000);
  });
});

describe('sparse and mapped records', () => {
  it('omits publisher, language and cover, and returns the candidate', async () => {
    const { result } = await lookup({ title: 'Synthetic Sparse Record', authors: ['Test Author'] });
    expect(result).toHaveLength(1);
    expect(result[0].releaseDate).toBe('2001');
    for (const k of ['publisher', 'language', 'coverUrl', 'description', 'series']) expect(k in result[0]).toBe(false);
  });

  it('builds a large cover URL from the cover id, without fetching it', async () => {
    const { result, urls } = await lookup({ title: 'Synthetic Cover Record', authors: ['Test Author'] });
    expect(result[0]).toMatchObject({ coverUrl: 'https://covers.openlibrary.org/b/id/8739161-L.jpg', publisher: 'Synthetic Press', language: 'en' });
    expect(urls.every((u) => !u.includes('covers.openlibrary.org'))).toBe(true);
  });

  it('has no coverUrl for a record with neither cover id nor ISBN', async () => {
    const { result } = await lookup({ title: 'Synthetic No Cover Record', authors: ['Test Author'] });
    expect(result).toHaveLength(1);
    expect('coverUrl' in result[0]).toBe(false);
  });

  it('sets no null field on any recorded candidate', async () => {
    const { result } = await lookup({ title: 'Dracula', authors: ['Bram Stoker'] });
    expect(result.length).toBeGreaterThan(0);
    for (const c of result) expect(Object.values(c).includes(null)).toBe(false);
  });
});

describe('query privacy', () => {
  it('sends only the title and the first author, plus the technical parameters', async () => {
    const { urls } = await lookup({ title: 'Dracula', authors: ['Bram Stoker', 'Second Author'] });
    expect(urls).toHaveLength(1);
    const params = [...new URL(urls[0]!).searchParams.keys()];
    expect(params).toEqual(['title', 'author', 'limit', 'fields']);
    expect(urls[0]).not.toContain('Second');
  });

  it('sends no title or author on the ISBN path, and at most 2 requests', async () => {
    const { urls } = await lookup({ title: 'Dracula', authors: ['Bram Stoker'], isbn: '978-0-14-143984-6' });
    expect(urls).toEqual(['https://openlibrary.org/isbn/9780141439846.json', 'https://openlibrary.org/works/OL85892W.json']);
  });
});

describe('helpers', () => {
  it.each([
    ['2003', '2003'],
    ['2003-05', '2003-05'],
    ['2003-05-17', '2003-05-17'],
    ['March 1, 2003', '2003-03-01'],
    ['Jan 2003', '2003-01'],
    ['c1999', '1999'],
    ['unknown', undefined],
    [1897, '1897'],
    [12, undefined],
  ])('releaseDate %s', (raw, expected) => {
    expect(releaseDate(raw)).toBe(expected);
  });

  it.each([
    ['eng', 'en'],
    ['/languages/fre', 'fr'],
    [{ key: '/languages/gle' }, 'ga'],
    ['xxx', undefined],
    [3, undefined],
  ])('languageTag %j', (raw, expected) => {
    expect(languageTag(raw)).toBe(expected);
  });

  it('coverUrl skips -1, then falls back to a valid ISBN', () => {
    expect(coverUrl([-1, 42])).toBe('https://covers.openlibrary.org/b/id/42-L.jpg');
    expect(coverUrl([-1], '9780141439846')).toBe('https://covers.openlibrary.org/b/isbn/9780141439846-L.jpg');
    expect(coverUrl([-1], 'junk')).toBeUndefined();
    expect(coverUrl(undefined)).toBeUndefined();
  });
});
