// The first-party Open Library plugin (REF-302) stays a valid SDK project: `validate` accepts its manifest, `build`
// bundles it, and the bundle exposes the metadata entry point and no other. Its recorded fixtures are the answers
// the offline tests (REF-303 to REF-307) replay, so they are checked here: every lookup of the BDD inputs
// (tools/test/support/open-library.js, LOOKUPS) has a fixture at its exact request URL, every URL is HTTPS on a host
// the manifest allows, and no file holds a cookie or a token. The repository copy is never written: the build runs
// in a temporary copy, because `build` rewrites the manifest's hash.
import { cpSync, mkdtempSync, readdirSync, readFileSync, rmSync, statSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterAll, describe, expect, it } from 'vitest';
import { type Output, run, runAsync } from '../src/cli.js';
import { loadFixtureDir, MockHost, parseFixtureFile, PluginFault } from '../src/index.js';

interface Captured extends Output {
  stdout: string;
  stderr: string;
}

function capture(): Captured {
  const io = {
    stdout: '',
    stderr: '',
    out(text: string) {
      io.stdout += text;
    },
    err(text: string) {
      io.stderr += text;
    },
  };
  return io;
}

const REPO = resolve(dirname(fileURLToPath(import.meta.url)), '../../..');
const PLUGIN_DIR = join(REPO, 'plugins/org.golpo.openlibrary');
const SUPPORT = join(REPO, 'tools/test/support/open-library.js');
const METADATA_ENTRY_POINTS = ['lookupMetadata'];
const OTHER_ENTRY_POINTS = [
  'search',
  'getDetails',
  'getDownload',
  'signIn',
  'signOut',
  'getAccount',
  'acquire',
  'pushProgress',
  'pullProgress',
  'searchTexts',
  'getTextDownload',
];

const scratch: string[] = [];
afterAll(() => {
  for (const dir of scratch.splice(0)) rmSync(dir, { recursive: true, force: true });
});

describe('the Open Library reference plugin skeleton (REF-302)', () => {
  it('is accepted by golpo-plugin validate', () => {
    const io = capture();
    expect(run(['validate', PLUGIN_DIR], io), io.stdout + io.stderr).toBe(0);
  });

  it('builds into a bundle with the metadata entry point and no other', async () => {
    const dir = mkdtempSync(join(tmpdir(), 'golpo-openlibrary-test-'));
    scratch.push(dir);
    const copy = join(dir, 'org.golpo.openlibrary');
    cpSync(PLUGIN_DIR, copy, {
      recursive: true,
      filter: (path) => !/(^|\/)(node_modules|dist|\.dev-keys)(\/|$)/.test(path.slice(PLUGIN_DIR.length)),
    });

    const io = capture();
    expect(await runAsync(['build', copy], io), io.stdout + io.stderr).toBe(0);

    const manifest = JSON.parse(readFileSync(join(copy, 'manifest.json'), 'utf8'));
    const bundle = readFileSync(join(copy, manifest.bundle.file as string), 'utf8');
    const host = new MockHost({ manifest, fixturesDir: join(copy, 'fixtures') });
    const engine = await host.load(bundle, { entryPoints: METADATA_ENTRY_POINTS });
    try {
      for (const name of OTHER_ENTRY_POINTS) {
        const error = await engine.call(name, []).then(
          () => undefined,
          (e: unknown) => e,
        );
        expect(error, name).toBeInstanceOf(PluginFault);
        expect((error as PluginFault).reason, name).toBe('missing-entry-point');
      }
    } finally {
      await engine.dispose();
    }
  });
});

describe('the Open Library fixtures (REF-302)', () => {
  const FIXTURES = join(PLUGIN_DIR, 'fixtures');
  const manifest = JSON.parse(readFileSync(join(PLUGIN_DIR, 'manifest.json'), 'utf8')) as { permissions: { network: string[] } };
  const files = readdirSync(FIXTURES)
    .filter((f) => f.endsWith('.json'))
    .sort();
  const MAX_BYTES = 50 * 1024;
  const FIELDS = 'key,title,author_name,first_publish_year,cover_i,language,publisher,isbn';
  const SEARCH = 'https://openlibrary.org/search.json';
  const search = (title: string, author: string) =>
    `${SEARCH}?title=${encodeURIComponent(title)}&author=${encodeURIComponent(author)}&limit=10&fields=${FIELDS}`;
  const isbn = (digits: string) => `https://openlibrary.org/isbn/${digits}.json`;

  // The request URLs each LOOKUPS entry of tools/test/support/open-library.js makes, in order (the plugin sends at
  // most two requests per lookup). A lookup whose ISBN has a fixture also lists its work record.
  const CONTRACT: Record<string, string[]> = {
    isbnMatch: [isbn('9780141439846'), 'https://openlibrary.org/books/OL10416488M.json', 'https://openlibrary.org/works/OL85892W.json'],
    badChecksum: [search('Dracula', 'Bram Stoker')],
    ranked: [search('Dracula', 'Bram Stoker')],
    noResults: [search('zzz-no-such-book', 'Nobody Atall')],
    descriptionObject: [isbn('9780000000019'), 'https://openlibrary.org/works/OL99990001W.json'],
    sparse: [search('Synthetic Sparse Record', 'Test Author')],
    withCover: [search('Synthetic Cover Record', 'Test Author')],
    noCover: [search('Synthetic No Cover Record', 'Test Author')],
    rateLimited: [search('Synthetic Rate Limited 120', 'Test Author')],
    serverError: [search('Synthetic Server Error', 'Test Author')],
    cached: [search('Synthetic Cached Lookup', 'Test Author')],
    uncachedOffline: [search('Synthetic Uncached Offline', 'Test Author')],
    weakMatch: [search('Synthetic Weak Match', 'Unknown Writer')],
  };

  const allowed = (host: string) =>
    manifest.permissions.network.some((p) =>
      p.startsWith('*.') ? host.split('.').length === p.split('.').length && host.endsWith(p.slice(1)) : host === p,
    );

  it('every fixture file parses with the SDK fixture loader and is within the size bound', () => {
    expect(files.length).toBeGreaterThan(0);
    let total = 0;
    for (const f of files) {
      const path = join(FIXTURES, f);
      expect(statSync(path).size, f).toBeLessThanOrEqual(MAX_BYTES);
      total += parseFixtureFile(readFileSync(path, 'utf8'), f).length;
    }
    expect(loadFixtureDir(FIXTURES)).toHaveLength(total);
  });

  it('names every LOOKUPS entry of tools/test/support/open-library.js and gives it a fixture at the exact URL', () => {
    const source = readFileSync(SUPPORT, 'utf8');
    const start = source.indexOf('export const LOOKUPS');
    const block = source.slice(start, source.indexOf('};', start));
    const lookupKeys = [...block.matchAll(/^ {2}(\w+): \{/gm)].map((m) => m[1]);
    expect([...lookupKeys].sort()).toEqual(Object.keys(CONTRACT).sort());
    const requested = new Set(loadFixtureDir(FIXTURES).map((f) => f.request.url));
    for (const [key, urls] of Object.entries(CONTRACT)) {
      for (const url of urls) expect(requested, `${key}: ${url}`).toContain(url);
    }
  });

  it('answers the cached lookup with a 200 and then an offline failure for the same request', () => {
    const cachedUrl = search('Synthetic Cached Lookup', 'Test Author');
    const answers = loadFixtureDir(FIXTURES).filter((f) => f.request.url === cachedUrl);
    expect(answers.map((f) => f.response?.status ?? f.failure?.reason)).toEqual([200, 'offline']);
  });

  it('holds the recorded and synthetic answers the scenarios need: ISBN, text, empty, 429, 503 and offline', () => {
    const all = loadFixtureDir(FIXTURES);
    const statuses = all.map((f) => f.response?.status);
    for (const status of [200, 302, 429, 503]) expect(statuses, `a fixture answers ${status}`).toContain(status);
    expect(all.some((f) => f.failure?.reason === 'offline'), 'an offline failure').toBe(true);
    expect(
      all.some((f) => f.request.url === search('zzz-no-such-book', 'Nobody Atall') && JSON.stringify(f.response?.body).includes('"numFound":0')),
      'an empty search fixture',
    ).toBe(true);
    expect(all.some((f) => f.response?.status === 429 && f.response.headers?.['retry-after'] === '120'), '429 with Retry-After 120').toBe(true);
  });

  it('requests only HTTPS URLs on the hosts the manifest allows, and no cover image', () => {
    for (const f of loadFixtureDir(FIXTURES)) {
      const url = new URL(f.request.url);
      expect(url.protocol, f.request.url).toBe('https:');
      expect(allowed(url.hostname), f.request.url).toBe(true);
      expect(url.hostname, f.request.url).not.toBe('covers.openlibrary.org');
      expect(f.request.method, f.request.url).toBe('GET');
      const location = f.response?.headers?.['location'];
      if (typeof location === 'string') expect(allowed(new URL(location).hostname), location).toBe(true);
    }
  });

  it('holds no cookie, authorization header or token in any file', () => {
    for (const f of files) {
      const raw = readFileSync(join(FIXTURES, f), 'utf8');
      expect(raw, f).not.toMatch(/set-cookie|cookie|authorization|token=|api_key/i);
    }
  });
});
