// ISBN lookup of the Open Library plugin (REF-303), run in the SDK's MockHost with the recorded fixtures: no network.
import { readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeAll, describe, expect, it } from 'vitest';
import { bundlePlugin, type HarnessEngine, MockHost, parseFixtureFile, PluginFault } from '@golpoaudio/plugin-sdk';
import { normalizeIsbn } from '../src/isbn.js';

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
  const urls = () => host.calls.filter((c) => c.member === 'fetch').map((c) => String(c.args[0]));
  try {
    return { result: (await engine.call('lookupMetadata', [query])) as any[], urls: urls() };
  } catch (error) {
    if (error instanceof PluginFault) return { fault: error, urls: urls() };
    throw error;
  }
}

describe('normalizeIsbn', () => {
  it.each([
    ['9780141439846', '9780141439846'],
    ['978-0-14-143984-6', '9780141439846'],
    ['978 0 14 143984 6', '9780141439846'],
    ['0-14-143984-X', '014143984X'],
    ['0-14-143984-x', '014143984X'],
    ['0141439842', undefined],
    ['080442957X', '080442957X'],
    ['080442957x', '080442957X'],
    ['9780141439847', undefined],
    ['0141439843', undefined],
    ['080442957', undefined],
    ['978014143984X', undefined],
    ['abc', undefined],
    ['', undefined],
  ])('%s -> %s', (input, expected) => {
    expect(normalizeIsbn(input)).toBe(expected);
  });

  it('is undefined for a missing isbn', () => {
    expect(normalizeIsbn(undefined)).toBeUndefined();
  });
});

describe('lookupMetadata by ISBN', () => {
  it('returns the edition first with confidence 1, hyphens removed', async () => {
    const { result, urls } = await lookup({ title: 'Dracula', authors: ['Bram Stoker'], isbn: '978-0-14-143984-6' });
    expect(urls[0]).toBe('https://openlibrary.org/isbn/9780141439846.json');
    expect(result?.[0]).toMatchObject({ id: 'OL10416488M', title: 'Dracula', authors: ['Bram Stoker'], confidence: 1 });
  });

  it('accepts a bare ISBN-13', async () => {
    const { result } = await lookup({ title: 'Dracula', authors: [], isbn: '9780141439846' });
    expect(result?.[0]?.confidence).toBe(1);
  });

  it('does not send a bad checksum and hands over to the text lookup', async () => {
    const { urls, result } = await lookup({ title: 'Dracula', authors: ['Bram Stoker'], isbn: '9780141439847' });
    expect(urls.some((u) => u.includes('/isbn/'))).toBe(false);
    expect(urls).toHaveLength(1);
    expect(result?.[0]?.confidence).toBeLessThan(1);
  });

  it('hands over to the text lookup when Open Library has no such edition', async () => {
    // A valid ISBN-13 with no fixture would be an unmatched request; use an inline 404 instead.
    const host = new MockHost({
      manifest: MANIFEST,
      fixtures: parseFixtureFile(
        JSON.stringify({
          format: 1,
          fixtures: [
            {
              request: { method: 'GET', url: 'https://openlibrary.org/isbn/9780000000002.json' },
              response: { status: 404, headers: { 'content-type': 'application/json' }, body: { json: { error: 'notfound' } } },
            },
          ],
        }),
        'inline',
      ),
    });
    const engine = await host.load(bundle, { entryPoints: ['lookupMetadata'] });
    open.push(engine);
    // The text search that follows has no fixture here, so the unmatched request fails; the ISBN request came first.
    await expect(engine.call('lookupMetadata', [{ title: 'X', authors: [], isbn: '978-0-00-000000-2' }])).rejects.toThrow();
    const urls = host.calls.filter((c) => c.member === 'fetch').map((c) => String(c.args[0]));
    expect(urls[0]).toContain('/isbn/9780000000002.json');
    expect(urls[1]).toContain('/search.json?title=X');
  });
});
