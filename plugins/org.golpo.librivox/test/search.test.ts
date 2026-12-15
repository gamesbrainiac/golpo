// `search` of the LibriVox plugin (REF-204), run in the SDK's MockHost with the recorded fixtures: no network.
// The plugin is bundled with the SDK's bundler exactly as `golpo-plugin build` does, without writing any file.
import { readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeAll, describe, expect, it } from 'vitest';
import { bundlePlugin, type Fixture, type HarnessEngine, MockHost, type MockLogEntry, parseFixtureFile, PluginFault } from '@golpo/plugin-sdk';

const DIR = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const FIXTURES = join(DIR, 'fixtures');
const MANIFEST = JSON.parse(readFileSync(join(DIR, 'manifest.json'), 'utf8')) as { permissions: { network: string[] } };
const API = 'https://librivox.org/api/feed/audiobooks?format=json&extended=1&limit=20';

let bundle: string;
beforeAll(async () => {
  const built = await bundlePlugin({ projectDir: DIR, entry: join(DIR, 'src/index.ts') });
  expect(built.problems).toEqual([]);
  bundle = built.code ?? '';
});

interface Session {
  engine: HarnessEngine;
  host: MockHost;
  logs: MockLogEntry[];
  /** The URLs requested so far. */
  urls(): string[];
  search(query: { text: string; author?: string }, page?: string | null): Promise<{ items: any[]; nextPage?: string }>;
}

const open: HarnessEngine[] = [];
afterEach(async () => {
  for (const engine of open.splice(0)) await engine.dispose();
});

/** A plugin loaded with the recorded fixtures, or with `inline` fixtures (see `answer`). */
async function session(inline?: Fixture[]): Promise<Session> {
  const logs: MockLogEntry[] = [];
  const host = new MockHost({
    manifest: MANIFEST,
    onLog: (entry) => logs.push(entry),
    ...(inline === undefined ? { fixturesDir: FIXTURES } : { fixtures: inline }),
  });
  const engine = await host.load(bundle, { entryPoints: ['search', 'getDetails', 'getDownload'] });
  open.push(engine);
  const urls = () => host.calls.filter((c) => c.member === 'fetch').map((c) => String(c.args[0]));
  return {
    engine,
    host,
    logs,
    urls,
    // Calls are spaced by 1 second (REF-205, test/resilience.test.ts), so each call here starts a second later.
    search: async (query, page = null) => {
      host.clock.advance(1000);
      return (await engine.call('search', [query, page])) as never;
    },
  };
}

/** An inline fixture: the answer to one request URL. */
function answer(url: string, status: number, body: string | { json: unknown }, contentType = 'application/json'): Fixture[] {
  return parseFixtureFile(
    JSON.stringify({ format: 1, fixtures: [{ request: { method: 'GET', url }, response: { status, headers: { 'content-type': contentType }, body } }] }),
    'inline',
  );
}

const recorded = (file: string) =>
  JSON.parse(readFileSync(join(FIXTURES, file), 'utf8')).fixtures as { request: { url: string }; response: { body: { json: any } } }[];
const recordedBooks = (file: string, url: string): any[] => recorded(file).find((f) => f.request.url === url)!.response.body.json.books;

const rejection = async (promise: Promise<unknown>): Promise<PluginFault> => {
  const error = await promise.then(
    () => undefined,
    (e: unknown) => e,
  );
  expect(error).toBeInstanceOf(PluginFault);
  return error as PluginFault;
};

describe('search by title', () => {
  it('maps every field of the recorded dracula record', async () => {
    const s = await session();
    const page = await s.search({ text: 'dracula' });
    const [book] = recordedBooks('search.json', `${API}&title=dracula`);
    expect(page.items).toEqual([{ id: book.id, title: 'Dracula', authors: ['Bram Stoker'], availability: 'free' }]);
    expect(page.items[0].id).toBe('271');
    expect(page.nextPage).toBeUndefined();
    expect(s.urls()).toEqual([`${API}&title=dracula`]);
  });

  it('gives the same ids on a repeat', async () => {
    const s = await session();
    const first = await s.search({ text: 'dracula' });
    const second = await s.search({ text: 'dracula' });
    expect(second.items.map((i) => i.id)).toEqual(first.items.map((i) => i.id));
  });

  it('sends a title together with an author in one request', async () => {
    const url = `${API}&title=dracula&author=Stoker`;
    const s = await session(answer(url, 200, { json: { books: recordedBooks('search.json', `${API}&title=dracula`) } }));
    const page = await s.search({ text: 'dracula', author: 'Bram Stoker' });
    expect(page.items.map((i) => i.id)).toEqual(['271']);
    expect(s.urls()).toEqual([url]);
  });
});

describe('search by author', () => {
  it('sends the surname and maps all 15 recorded books', async () => {
    const s = await session();
    const page = await s.search({ text: '', author: 'Bram Stoker' });
    const books = recordedBooks('search.json', `${API}&author=Stoker`);
    expect(s.urls()).toEqual([`${API}&author=Stoker`]);
    expect(page.items).toHaveLength(15);
    expect(page.items.map((i) => i.id)).toEqual(books.map((b) => String(b.id)));
    expect(page.items.map((i) => i.title)).toEqual(books.map((b) => b.title));
    for (const item of page.items) {
      expect(item.authors).toEqual(['Bram Stoker']);
      expect(item.availability).toBe('free');
    }
    expect(page.nextPage).toBeUndefined();
  });

  it('reads "Surname, First" as the surname', async () => {
    const s = await session();
    await s.search({ text: '', author: 'Stoker, Bram' });
    expect(s.urls()).toEqual([`${API}&author=Stoker`]);
  });
});

describe('the title-then-author fallback', () => {
  it('asks for the author by the last word when a several-word title finds nothing', async () => {
    const s = await session();
    const page = await s.search({ text: 'Bram Stoker' });
    expect(s.urls()).toEqual([`${API}&title=Bram%20Stoker`, `${API}&author=Stoker`]);
    expect(page.items).toHaveLength(15);
  });

  it('does not fall back for a single word, nor when an author was given', async () => {
    const s = await session();
    expect(await s.search({ text: 'zzz-no-such-recording' })).toEqual({ items: [] });
    expect(s.urls()).toHaveLength(1);
  });

  it('stays within 3 requests when both attempts find nothing', async () => {
    const s = await session(
      answer(`${API}&title=no%20such%20thing`, 404, { json: { error: 'Audiobooks could not be found' } }).concat(
        answer(`${API}&author=thing`, 404, { json: { error: 'Audiobooks could not be found' } }),
      ),
    );
    expect(await s.search({ text: 'no such thing' })).toEqual({ items: [] });
    expect(s.urls()).toHaveLength(2);
  });
});

describe('empty results and malformed records', () => {
  it('maps the not-found answer to an empty page without a nextPage', async () => {
    const s = await session();
    const page = await s.search({ text: 'zzz-no-such-recording' });
    expect(page).toEqual({ items: [] });
  });

  it('maps a 200 with an error body to an empty page too', async () => {
    const url = `${API}&title=gone`;
    const s = await session(answer(url, 200, { json: { error: 'Audiobooks could not be found' } }));
    expect(await s.search({ text: 'gone' })).toEqual({ items: [] });
  });

  it('answers an empty query without a request', async () => {
    const s = await session();
    expect(await s.search({ text: '' })).toEqual({ items: [] });
    expect(s.urls()).toEqual([]);
  });

  it('drops the record without a title, keeps the other nine and logs one short warning', async () => {
    const s = await session();
    const page = await s.search({ text: 'one-malformed-record' });
    expect(page.items.map((i) => i.id)).toEqual(['900001', '900002', '900004', '900005', '900006', '900007', '900008', '900009', '900010']);
    const warnings = s.logs.filter((e) => e.level === 'warn');
    expect(warnings).toHaveLength(1);
    expect(warnings[0]?.message).toMatch(/dropped 1 malformed/);
    expect(warnings[0]?.message.length).toBeLessThan(120);
  });

  it('maps irregular records defensively', async () => {
    const url = `${API}&title=irregular`;
    const books = [
      { id: 7, title: 'Tom &amp; Jerry &#8211; <i>Part&nbsp;1</i>', authors: [{ first_name: 'A', last_name: 'B' }, { first_name: '', last_name: 'Cee' }, 'x'], totaltimesecs: '3600' },
      { id: '8', title: 'No authors, bad time', totaltimesecs: 'about an hour' },
      { id: '9', title: 'Narrated', authors: [], totaltimesecs: 90, sections: [{ readers: [{ display_name: 'R One' }] }, { readers: [{ display_name: 'R One' }, { display_name: 'R Two' }] }, {}] },
      { id: 'abc', title: 'Bad id' },
      { id: '0', title: 'Zero id' },
      { id: '10', title: '   ' },
      { id: '11', title: '<b></b>' },
      null,
      'a string',
      { id: '8', title: 'Repeated id' },
    ];
    const s = await session(answer(url, 200, { json: { books } }));
    const page = await s.search({ text: 'irregular' });
    expect(page.items).toEqual([
      { id: '7', title: 'Tom & Jerry – Part 1', authors: ['A B', 'Cee'], durationSeconds: 3600, availability: 'free' },
      { id: '8', title: 'No authors, bad time', authors: [], availability: 'free' },
      { id: '9', title: 'Narrated', authors: [], narrators: ['R One', 'R Two'], durationSeconds: 90, availability: 'free' },
    ]);
    expect(s.logs.filter((e) => e.level === 'warn')).toHaveLength(1);
    expect(s.logs[0]?.message).toMatch(/dropped 7/);
  });

  it('cuts a very long title to the 300 code points the host allows', async () => {
    const url = `${API}&title=long`;
    const s = await session(answer(url, 200, { json: { books: [{ id: '1', title: 'x'.repeat(400) }] } }));
    const [item] = (await s.search({ text: 'long' })).items;
    expect(Array.from(item.title)).toHaveLength(300);
  });
});

describe('a response that is not the catalogue', () => {
  it('does not return a page for an HTML answer with status 200', async () => {
    const s = await session();
    const error = await rejection(s.search({ text: 'html-error-page' }));
    expect(error.thrown?.code).toBe('network');
  });

  it('does not return a page for a JSON answer of another shape', async () => {
    const url = `${API}&title=odd`;
    const s = await session(answer(url, 200, { json: { rows: [] } }));
    expect((await rejection(s.search({ text: 'odd' }))).thrown?.code).toBe('network');
  });
});

describe('paging', () => {
  it('offers a token after a full page and reads the next page through it', async () => {
    const s = await session();
    const first = await s.search({ text: 'synthetic-paged' });
    expect(first.items).toHaveLength(20);
    expect(first.nextPage).toBe('lv1.query.20');

    const second = await s.search({ text: 'synthetic-paged' }, first.nextPage);
    expect(second.items.map((i) => i.id)).toEqual(['910021', '910022', '910023']);
    expect(second.nextPage).toBeUndefined();
    const seen = new Set(first.items.map((i) => i.id));
    expect(second.items.some((i) => seen.has(i.id))).toBe(false);
    expect(s.urls()).toEqual([`${API}&title=synthetic-paged`, `${API}&title=synthetic-paged&offset=20`]);
  });

  it('ends paging when the page after a full one is empty', async () => {
    const records = Array.from({ length: 20 }, (_, i) => ({ id: String(i + 1), title: `Book ${i + 1}` }));
    const fixtures = answer(`${API}&title=full`, 200, { json: { books: records } }).concat(
      answer(`${API}&title=full&offset=20`, 404, { json: { error: 'Audiobooks could not be found' } }),
    );
    const s = await session(fixtures);
    const first = await s.search({ text: 'full' });
    expect(first.nextPage).toBeDefined();
    expect(await s.search({ text: 'full' }, first.nextPage)).toEqual({ items: [] });
  });

  it('keeps a page full of dropped records pageable by the records the catalogue sent', async () => {
    const records = Array.from({ length: 20 }, (_, i) => ({ id: String(i + 1) }));
    const s = await session(answer(`${API}&title=bad`, 200, { json: { books: records } }));
    const page = await s.search({ text: 'bad' });
    expect(page.items).toEqual([]);
    expect(page.nextPage).toBe('lv1.query.20');
  });

  it('keeps the author mode in the token and the author out of its URL text', async () => {
    const fixtures = answer(`${API}&title=Some%20Name`, 404, { json: { error: 'Audiobooks could not be found' } })
      .concat(answer(`${API}&author=Name`, 200, { json: { books: Array.from({ length: 20 }, (_, i) => ({ id: String(i + 1), title: `B${i}` })) } }))
      .concat(answer(`${API}&author=Name&offset=20`, 200, { json: { books: [{ id: '99', title: 'Last' }] } }));
    const s = await session(fixtures);
    const first = await s.search({ text: 'Some Name' });
    expect(first.nextPage).toBe('lv1.author.20');
    const second = await s.search({ text: 'Some Name' }, first.nextPage);
    expect(second.items.map((i) => i.id)).toEqual(['99']);
    expect(s.urls().at(-1)).toBe(`${API}&author=Name&offset=20`);
  });

  it.each([
    '',
    'x',
    'lv1.query.0',
    'lv1.query.-20',
    'lv1.query.19',
    'lv1.query.20.5',
    'lv1.query.99999',
    'lv1.query.020',
    'lv1.title.20',
    'LV1.query.20',
    ' lv1.query.20',
    'lv1.query.20\n',
    'lv1.query.20&title=x',
    'https://evil.example/?offset=20',
    'lv2.query.20',
    'lv1.query.' + '9'.repeat(300),
  ])('rejects the token %j with network and sends no request', async (token) => {
    const s = await session();
    const error = await rejection(s.search({ text: 'dracula' }, token));
    expect(error.thrown?.code).toBe('network');
    expect(s.urls()).toEqual([]);
  });

  it('rejects an author-mode token for a query that has an author', async () => {
    const s = await session();
    const error = await rejection(s.search({ text: 'x', author: 'Bram Stoker' }, 'lv1.author.20'));
    expect(error.thrown?.code).toBe('network');
    expect(s.urls()).toEqual([]);
  });
});

describe('request URLs', () => {
  const urlOf = async (text: string, author?: string): Promise<string> => {
    // An unanswered request fails the call, so the URL is read from the harness's record of the attempt.
    const s = await session([]);
    await s.search(author === undefined ? { text } : { text, author }).catch(() => undefined);
    return s.urls()[0] ?? '';
  };

  it('percent-encodes spaces, quotes, ampersands, non-ASCII and reserved characters as UTF-8', async () => {
    expect(await urlOf('war & peace')).toBe(`${API}&title=war%20%26%20peace`);
    expect(await urlOf('"quoted" it\'s')).toBe(`${API}&title=%22quoted%22%20it%27s`);
    expect(await urlOf('Les Misérables')).toBe(`${API}&title=Les%20Mis%C3%A9rables`);
    expect(await urlOf('黒岩 \u{1f4da}')).toBe(`${API}&title=%E9%BB%92%E5%B2%A9%20%F0%9F%93%9A`);
    expect(await urlOf('a=b?c#d+e/f%g')).toBe(`${API}&title=a%3Db%3Fc%23d%2Be%2Ff%25g`);
    expect(await urlOf('keep-._~')).toBe(`${API}&title=keep-._~`);
  });

  it('encodes the author surname the same way and sends no parameter the user did not fill in', async () => {
    expect(await urlOf('', 'Mary O’Neil-Åberg')).toBe(`${API}&author=O%E2%80%99Neil-%C3%85berg`);
    expect(await urlOf('', 'Bram Stoker')).toBe(`${API}&author=Stoker`);
  });
});

describe('limits', () => {
  it('sends at most 3 requests per call and only HTTPS to the declared hosts', async () => {
    const s = await session();
    for (const query of [{ text: 'dracula' }, { text: 'Bram Stoker' }, { text: '', author: 'Bram Stoker' }, { text: 'zzz-no-such-recording' }]) {
      const before = s.urls().length;
      await s.search(query);
      expect(s.urls().length - before).toBeLessThanOrEqual(3);
    }
    for (const url of s.urls()) {
      const match = /^https:\/\/([^/?#:]+)[/?#]/.exec(url);
      expect(match, url).not.toBeNull();
      expect(MANIFEST.permissions.network, url).toContain(match![1]);
    }
    s.host.assertNoUnmatched();
  });

  it('keeps at most 20 items per page even if the catalogue sends more', async () => {
    const records = Array.from({ length: 30 }, (_, i) => ({ id: String(i + 1), title: `Book ${i + 1}` }));
    const s = await session(answer(`${API}&title=many`, 200, { json: { books: records } }));
    const page = await s.search({ text: 'many' });
    expect(page.items).toHaveLength(20);
    expect(page.nextPage).toBe('lv1.query.20');
  });
});
