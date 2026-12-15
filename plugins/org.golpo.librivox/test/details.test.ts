// `getDetails` of the LibriVox plugin (REF-206), run in the SDK's MockHost with the recorded fixtures: no network.
import { readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeAll, describe, expect, it } from 'vitest';
import { bundlePlugin, type Fixture, type HarnessEngine, MockHost, parseFixtureFile, PluginFault } from '@golpo/plugin-sdk';

const DIR = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const MANIFEST = JSON.parse(readFileSync(join(DIR, 'manifest.json'), 'utf8')) as { permissions: { network: string[] } };
const FEED = 'https://librivox.org/api/feed/audiobooks?format=json&extended=1';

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

function inline(id: string, status: number, body: unknown, contentType = 'application/json'): Fixture[] {
  const response = { status, headers: { 'content-type': contentType }, body: typeof body === 'string' ? body : { json: body } };
  return parseFixtureFile(JSON.stringify({ format: 1, fixtures: [{ request: { method: 'GET', url: `${FEED}&id=${id}` }, response }] }), 'inline');
}

async function load(fixtures?: Fixture[]) {
  const host = new MockHost({ manifest: MANIFEST, ...(fixtures === undefined ? { fixturesDir: join(DIR, 'fixtures') } : { fixtures }) });
  const engine = await host.load(bundle, { entryPoints: ['search', 'getDetails', 'getDownload'] });
  open.push(engine);
  host.clock.advance(1000);
  const urls = () => host.calls.filter((c) => c.member === 'fetch').map((c) => String(c.args[0]));
  return { host, urls, details: async (id: string): Promise<any> => engine.call('getDetails', [id]) };
}

const failure = async (promise: Promise<unknown>): Promise<PluginFault> => {
  const error = await promise.then(
    () => undefined,
    (e: unknown) => e,
  );
  expect(error).toBeInstanceOf(PluginFault);
  return error as PluginFault;
};

/** A record with the given description and one reader. */
const record = (extra: Record<string, unknown>) => ({
  books: [
    {
      id: '77',
      title: 'Test Book',
      url_librivox: 'https://librivox.org/test-book/',
      language: 'English',
      copyright_year: '1900',
      authors: [{ first_name: 'A', last_name: 'Writer' }],
      sections: [{ section_number: '1', title: 'One', playtime: '60', readers: [{ display_name: 'Reader One' }] }],
      ...extra,
    },
  ],
});

describe('getDetails with the recorded fixtures', () => {
  it('maps the 12-section recording', async () => {
    const s = await load();
    const d = await s.details('56');
    expect(s.urls()).toEqual([`${FEED}&id=56`]);
    expect(d.id).toBe('56');
    expect(d.title).toBe('Secret Garden');
    expect(d.authors).toEqual(['Frances Hodgson Burnett']);
    expect(d.narrators).toEqual(['Kara Shallenberg (1969-2023)']);
    expect(d.availability).toBe('free');
    expect(d.acquireMethods).toEqual(['free']);
    expect(d.language).toBe('en');
    expect(d.releaseDate).toBe('1909');
    expect(d.durationSeconds).toBe(32905);
    expect(d.sizeBytes).toBeUndefined();
    expect(d.chapters).toHaveLength(12);
    expect(d.chapters[0]).toEqual({ title: 'There is No One Left', durationSeconds: 808 });
    expect(d.chapters[1]).toEqual({ title: 'Mistress Mary Quite Contrary', durationSeconds: 1056 });
  });

  it('ends the description with the attribution line', async () => {
    const d = await (await load()).details('56');
    const lines = d.description.split('\n');
    expect(lines.at(-1)).toBe(
      'This recording is in the public domain, read by LibriVox volunteers Kara Shallenberg (1969-2023). LibriVox page: https://librivox.org/the-secret-garden-by-frances-hodgson-burnett/',
    );
    expect(lines.at(-2)).toBe('');
    expect(d.description).toContain('Mary Lennox is a spoiled');
  });

  it('rejects an unknown recording (404) with not-entitled and reason not-found', async () => {
    const s = await load();
    const error = await failure(s.details('999999999'));
    expect(error.thrown?.code).toBe('not-entitled');
    expect(error.thrown?.reason).toBe('not-found');
  });

  it('refuses an id that cannot be a catalogue id without a request', async () => {
    const s = await load();
    for (const id of ['', '0', 'abc', '5&format=xml', '12 ', '-1', '9'.repeat(17)]) {
      const error = await failure(s.details(id));
      expect(error.thrown?.code).toBe('not-entitled');
      expect(error.thrown?.reason).toBe('not-found');
    }
    expect(s.urls()).toEqual([]);
  });
});

describe('the description is plain text', () => {
  const describe1 = async (description: string) => (await (await load(inline('77', 200, record({ description })))).details('77')).description as string;
  const body = (text: string) => text.slice(0, text.lastIndexOf('\n\n'));

  it('drops tags, script text, comments and decodes references once', async () => {
    const text = body(
      await describe1(
        '<p class="a>b">Hello &amp; <b>welcome</b></p><script>alert("x")</script><style>p{}</style><!-- hidden --><p>Caf&eacute; &#233; &#x41; &lt;b&gt;kept&lt;/b&gt; &amp;lt;</p>',
      ),
    );
    expect(text).toBe('Hello & welcome\n\nCaf&eacute; é A <b>kept</b> &lt;');
    expect(text).not.toMatch(/alert|hidden|p\{\}/);
  });

  it('is not fooled by upper case, odd closers or unfinished tags', async () => {
    expect(body(await describe1('a<SCRIPT type="x">1 < 2</SCRIPT >b'))).toBe('ab');
    expect(body(await describe1('before<script>never closed'))).toBe('before');
    expect(body(await describe1('before <a href="x'))).toBe('before');
    expect(body(await describe1('1 < 2 and 3 > 2'))).toBe('1 < 2 and 3 > 2');
    expect(body(await describe1('one<br>two<br/>three'))).toBe('one\ntwo\nthree');
  });

  it('keeps the attribution when the catalogue text is huge', async () => {
    const description = await describe1('word '.repeat(5000));
    expect(Array.from(description).length).toBeLessThanOrEqual(10000);
    expect(description.split('\n').at(-1)).toMatch(/public domain.*volunteers.*https:\/\/librivox\.org\//);
  });

  it('is only the attribution when the record has no description', async () => {
    const d = await (await load(inline('77', 200, record({})))).details('77');
    expect(d.description).toMatch(/^This recording is in the public domain/);
    expect(d.description).not.toContain('\n');
  });
});

describe('record irregularities', () => {
  it('names an untitled section by its number, orders by section number and drops a bad playtime', async () => {
    const sections = [
      { section_number: '2', title: '', playtime: 'soon' },
      { section_number: '1', title: ' <i>First</i> ', playtime: '5' },
    ];
    const d = await (await load(inline('77', 200, record({ sections })))).details('77');
    expect(d.chapters).toEqual([{ title: 'First', durationSeconds: 5 }, { title: 'Section 2' }]);
    expect(d.narrators).toBeUndefined();
    expect(d.description).toContain('read by LibriVox volunteers.');
  });

  it('omits chapters, language and date it cannot read, and uses the site link without a page url', async () => {
    const d = await (await load(inline('77', 200, record({ sections: [], language: 'Klingon', copyright_year: 'n.d.', url_librivox: 'http://x.example/' })))).details('77');
    expect(d.chapters).toBeUndefined();
    expect(d.language).toBeUndefined();
    expect(d.releaseDate).toBeUndefined();
    expect(d.description.split('\n').at(-1)).toMatch(/https:\/\/librivox\.org\/$/);
  });
});

describe('failures', () => {
  it('maps an empty list or an answer for another id to not-found', async () => {
    for (const books of [[], record({ id: '78' }).books]) {
      const error = await failure((await load(inline('77', 200, { books }))).details('77'));
      expect(error.thrown?.code).toBe('not-entitled');
      expect(error.thrown?.reason).toBe('not-found');
    }
  });

  it('maps an HTML page with status 200 to network', async () => {
    const error = await failure((await load(inline('77', 200, '<html>oops</html>', 'text/html'))).details('77'));
    expect(error.thrown?.code).toBe('network');
  });

  it('maps 500 to network and 429 to rate-limited through the client', async () => {
    expect((await failure((await load(inline('77', 500, { error: 'x' }))).details('77'))).thrown?.code).toBe('network');
    expect((await failure((await load(inline('77', 429, { error: 'x' }))).details('77'))).thrown?.code).toBe('rate-limited');
  });

  it('answers a repeat from the cache without a second request', async () => {
    const s = await load();
    await s.details('56');
    await s.details('56');
    expect(s.urls()).toHaveLength(1);
  });
});
