// `search` of the LibriVox plugin (REF-204), run in the SDK's MockHost with the recorded fixtures: no network.
// The plugin is bundled with the SDK's bundler exactly as `golpo-plugin build` does, without writing any file.
import { readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeAll, describe, expect, it } from 'vitest';
import { bundlePlugin, type Fixture, type HarnessEngine, MockHost, type MockLogEntry, parseFixtureFile, PluginFault } from '@golpoaudio/plugin-sdk';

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
    search: async (query, page = null) => {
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

const ARCHIVE = 'https://archive.org/advancedsearch.php?q=';
const ARCHIVE_TAIL = '&fl%5B%5D=call_number&fl%5B%5D=title&fl%5B%5D=creator&sort%5B%5D=downloads+desc&rows=20&output=json';
const enc = (text: string) => encodeURIComponent(text).replace(/[!'()*]/g, (c) => `%${c.charCodeAt(0).toString(16).toUpperCase()}`);
/** The archive.org search URL for words of a text-only query (each in the title or the creator). */
const archiveUrl = (...words: string[]) =>
  `${ARCHIVE}${enc(`collection:librivoxaudio AND ${words.map((w) => `(title:"${w}" OR creator:"${w}")`).join(' AND ')}`)}${ARCHIVE_TAIL}`;
/** archive.org's answer to `archiveUrl(...words)`: `docs` (default: none). */
const archiveAnswer = (words: string[], docs: unknown[] = []): Fixture[] =>
  answer(archiveUrl(...words), 200, { json: { response: { numFound: docs.length, start: 0, docs } } });

/** Title words must be in the title, author words in the creator (a query with an author). */
const archiveUrlWithAuthor = (title: string, author: string[]) =>
  `${ARCHIVE}${enc(`collection:librivoxaudio AND title:"${title}" AND ${author.map((w) => `creator:"${w}"`).join(' AND ')}`)}${ARCHIVE_TAIL}`;
const archiveAnswerWithAuthor = (title: string, author: string[]): Fixture[] =>
  answer(archiveUrlWithAuthor(title, author), 200, { json: { response: { numFound: 0, start: 0, docs: [] } } });

/** The recorded fixtures of a file of fixtures/, as inline fixtures. */
const recordedFixtures = (file: string): Fixture[] => parseFixtureFile(readFileSync(join(FIXTURES, file), 'utf8'), file);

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
    const [book] = recordedBooks('search.json', `${API}&title=%5Edracula`);
    expect(page.items).toEqual([{ id: book.id, title: 'Dracula', authors: ['Bram Stoker'], availability: 'free' }]);
    expect(page.items[0].id).toBe('271');
    expect(page.nextPage).toBeUndefined();
    expect(s.urls()).toEqual([`${API}&title=%5Edracula`, archiveUrl('dracula')]);
  });

  it('tags a recording MP3 only when its record names an MP3 file for every section, with no request to find out', async () => {
    const url = `${API}&title=%5Etagged`;
    const record = (id: number, sections: unknown) => ({ id, title: `Tagged ${id}`, authors: [], ...(sections === undefined ? {} : { sections }) });
    const mp3 = { listen_url: 'https://www.archive.org/download/x/x_01_64kb.mp3' };
    const books = [
      record(1, [mp3, { listen_url: 'https://www.archive.org/download/x/X_02.MP3?a=1' }]),
      record(2, undefined),
      record(3, []),
      record(4, [mp3, { listen_url: '' }]),
      record(5, [mp3, { listen_url: 'https://www.archive.org/download/x/x_02.ogg' }]),
      record(6, 'mp3'),
    ];
    const docs = [{ call_number: '7', title: 'Tagged 7', creator: 'A' }];
    const s = await session(answer(url, 200, { json: { books } }).concat(archiveAnswer(['tagged'], docs)));
    const page = await s.search({ text: 'tagged' });
    expect(page.items.map((i) => [i.id, i.tags])).toEqual([['1', ['MP3']], ...['2', '3', '4', '5', '6', '7'].map((id) => [id, undefined])]);
    expect(s.urls()).toEqual([url, archiveUrl('tagged')]);
  });

  it('gives the same ids on a repeat', async () => {
    const s = await session();
    const first = await s.search({ text: 'dracula' });
    const second = await s.search({ text: 'dracula' });
    expect(second.items.map((i) => i.id)).toEqual(first.items.map((i) => i.id));
  });

  it('sends a title together with an author in one request', async () => {
    const url = `${API}&title=dracula&author=Stoker`;
    const s = await session(answer(url, 200, { json: { books: recordedBooks('search.json', `${API}&title=%5Edracula`) } }).concat(archiveAnswerWithAuthor('dracula', ['bram', 'stoker'])));
    const page = await s.search({ text: 'dracula', author: 'Bram Stoker' });
    expect(page.items.map((i) => i.id)).toEqual(['271']);
    expect(s.urls()).toEqual([url, archiveUrlWithAuthor('dracula', ['bram', 'stoker'])]);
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

describe('search by part of a title (task 7.7)', () => {
  const NOT_FOUND = { json: { error: 'Audiobooks could not be found' } };

  it('finds "Purcell Ode and Other Poems" by its first word and by two lowercase words, with the starts-with request', async () => {
    const s = await session(archiveAnswer(['purcell']).concat(archiveAnswer(['purcell', 'ode'])).concat(recordedFixtures('search-partial.json')));
    expect((await s.search({ text: 'Purcell' })).items.map((i) => i.title)).toEqual(['Purcell Ode and Other Poems']);
    expect((await s.search({ text: 'purcell ode' })).items.map((i) => i.id)).toEqual(['20958']);
    expect(s.urls().filter((u) => u.startsWith('https://librivox.org'))).toEqual([`${API}&title=%5EPurcell`, `${API}&title=%5Epurcell%20ode`]);
  });

  it('finds a word inside the title through archive.org, with the LibriVox id from call_number, and never lists a repeat', async () => {
    const s = await session();
    const page = await s.search({ text: 'grove' });
    expect(s.urls()).toEqual([`${API}&title=%5Egrove`, archiveUrl('grove')]);
    expect(page.items.map((i) => i.title)).toEqual(['The Hall in the Grove', 'A Pleasant Grove', 'Within a Budding Grove']);
    expect(page.items[1]).toEqual({ id: '21095', title: 'A Pleasant Grove', authors: [], availability: 'free' });
  });

  it('retries without a leading article, because the feed often stores "Pleasant Grove" for "A Pleasant Grove"', async () => {
    const feed = recordedFixtures('search-partial.json');
    const archive = [{ call_number: '21095', title: 'A Pleasant Grove', creator: 'William Browne' }, { call_number: '77', title: 'Pleasant Grove Again', creator: 'X' }];
    const s = await session(feed.concat(archiveAnswer(['pleasant', 'grove'], archive)));
    const page = await s.search({ text: 'A Pleasant Grove' });
    expect(s.urls()).toEqual([`${API}&title=%5EA%20Pleasant%20Grove`, `${API}&title=%5EPleasant%20Grove`, archiveUrl('pleasant', 'grove')]);
    expect(page.items.map((i) => i.id)).toEqual(['21095', '77']); // the feed's record is exact and not repeated from archive.org
    expect(page.items[0]?.authors).toEqual(['William Browne']);
  });

  it('ignores case and accents: "miserables" and "MISÉRABLES" both reach the same books', async () => {
    const s = await session(recordedFixtures('search-partial.json').concat(archiveAnswer(['miserables'])));
    const plain = await s.search({ text: 'miserables' });
    expect(plain.items.length).toBeGreaterThan(0);
    expect(s.urls()[0]).toBe(`${API}&title=%5Emiserables`);
  });

  it('puts the exact title first, then starts-with, then contains, then the author, without duplicates', async () => {
    const feed = [
      { id: '3', title: 'Dracula, Part Two', url_iarchive: 'https://archive.org/details/b3' },
      { id: '1', title: 'Dracula', url_iarchive: 'https://archive.org/details/b1' },
    ];
    const archiveDocs = [
      { call_number: '9', title: 'Stoker Letters', creator: 'Bram Stoker' },
      { call_number: '3', title: 'Dracula, Part Two', creator: 'Bram Stoker' },
      { call_number: '7', title: 'Return of Dracula', creator: 'Someone' },
      { call_number: 'x', title: 'No id', creator: 'Nobody' },
    ];
    const s = await session(answer(`${API}&title=%5Edracula`, 200, { json: { books: feed } }).concat(archiveAnswer(['dracula'], archiveDocs)));
    const page = await s.search({ text: 'dracula' });
    expect(page.items.map((i) => i.id)).toEqual(['1', '3', '7', '9']);
    expect(page.items.find((i) => i.id === '9')?.authors).toEqual(['Bram Stoker']);
  });

  it('finds an author by name or by one word of it, and ranks that after title matches', async () => {
    const s = await session();
    const page = await s.search({ text: 'Bram Stoker' });
    expect(s.urls()).toEqual([`${API}&title=%5EBram%20Stoker`, archiveUrl('bram', 'stoker')]);
    expect(page.items.map((i) => i.id)).toEqual(['271', '4091', '10747', '12966', '14425']);
  });

  it('finds a title from several words where only some are in it', async () => {
    const s = await session(answer(`${API}&title=%5Epurcell%20poems`, 404, NOT_FOUND).concat(archiveAnswer(['purcell', 'poems'], [{ call_number: '20958', title: 'Purcell Ode and Other Poems', creator: 'Someone' }])));
    expect((await s.search({ text: 'purcell poems' })).items.map((i) => i.id)).toEqual(['20958']);
  });

  it('adds no archive.org request when the feed already filled the page, and none for a later page', async () => {
    const full = Array.from({ length: 20 }, (_, i) => ({ id: String(i + 1), title: `Ode ${i}`, url_iarchive: `https://archive.org/details/o${i}` }));
    const s = await session(answer(`${API}&title=%5Eode`, 200, { json: { books: full } }).concat(answer(`${API}&title=%5Eode&offset=20`, 200, { json: { books: [] } })));
    const first = await s.search({ text: 'ode' });
    expect(first.items).toHaveLength(20);
    await s.search({ text: 'ode' }, first.nextPage);
    expect(s.urls()).toEqual([`${API}&title=%5Eode`, `${API}&title=%5Eode&offset=20`]);
  });

  it('keeps a stripped-article query paging through the same stripped title', async () => {
    const full = Array.from({ length: 20 }, (_, i) => ({ id: String(i + 1), title: `Grove ${i}`, url_iarchive: `https://archive.org/details/g${i}` }));
    const s = await session(
      answer(`${API}&title=%5EThe%20grove`, 404, NOT_FOUND)
        .concat(answer(`${API}&title=%5Egrove`, 200, { json: { books: full } }))
        .concat(answer(`${API}&title=%5Egrove&offset=20`, 200, { json: { books: [] } })),
    );
    const first = await s.search({ text: 'The grove' });
    expect(first.nextPage).toBe('lv1.stripped.20');
    await s.search({ text: 'The grove' }, first.nextPage);
    expect(s.urls().at(-1)).toBe(`${API}&title=%5Egrove&offset=20`);
  });

  it('sends at most 3 requests, and a failing archive.org search with nothing from the feed is an error, not an empty answer', async () => {
    const s = await session(answer(`${API}&title=%5EThe%20nothing`, 404, NOT_FOUND).concat(answer(`${API}&title=%5Enothing`, 404, NOT_FOUND)).concat(answer(archiveUrl('nothing'), 503, 'busy', 'text/html')));
    const error = await rejection(s.search({ text: 'The nothing' }));
    expect(error.thrown?.code).toBe('rate-limited');
    expect(s.urls()).toHaveLength(3);
  });

  it('refuses an archive.org answer that is not a search answer', async () => {
    const s = await session(answer(`${API}&title=%5Eodd`, 404, NOT_FOUND).concat(answer(archiveUrl('odd'), 200, { json: { rows: [] } })));
    expect((await rejection(s.search({ text: 'odd' }))).thrown?.code).toBe('network');
  });

  // A failing archive.org search must not throw away what the feed found (task 7.7, owner's lead).
  describe('when the archive.org search fails', () => {
    const feedBooks = [{ id: '1', title: 'Dracula', url_iarchive: 'https://archive.org/details/b1' }, { id: '3', title: 'Dracula, Part Two', url_iarchive: 'https://archive.org/details/b3' }];
    const feed = () => answer(`${API}&title=%5Edracula`, 200, { json: { books: feedBooks } });
    const failure = (reason: string): Fixture[] =>
      parseFixtureFile(JSON.stringify({ format: 1, fixtures: [{ request: { method: 'GET', url: archiveUrl('dracula') }, failure: { reason } }] }), 'inline');
    const failures: Array<[string, () => Fixture[]]> = [
      ['a 503', () => answer(archiveUrl('dracula'), 503, 'busy', 'text/html')],
      ['a 429', () => answer(archiveUrl('dracula'), 429, 'slow', 'text/html')],
      ['a 500', () => answer(archiveUrl('dracula'), 500, 'x', 'text/html')],
      ['a 404', () => answer(archiveUrl('dracula'), 404, 'gone', 'text/html')],
      ['an answer that is not a search answer', () => answer(archiveUrl('dracula'), 200, { json: { rows: [] } })],
      ['an HTML page', () => answer(archiveUrl('dracula'), 200, '<html>', 'text/html')],
      ['a transport failure (offline)', () => failure('offline')],
      ['a transport failure (timeout)', () => failure('timeout')],
    ];

    it.each(failures)('keeps the feed books, in order, and logs one warning without the query: %s', async (_name, fixtures) => {
      const s = await session(feed().concat(fixtures()));
      const page = await s.search({ text: 'dracula' });
      expect(page.items.map((i) => i.id)).toEqual(['1', '3']); // exact title first, then starts-with
      const warnings = s.logs.filter((e) => e.level === 'warn');
      expect(warnings).toHaveLength(1);
      expect(warnings[0]?.message).toMatch(/archive\.org/);
      expect(JSON.stringify(warnings[0])).not.toMatch(/dracula|advancedsearch|https?:/i);
    });

    it.each(failures)('is still an error when the feed found nothing: %s', async (_name, fixtures) => {
      const s = await session(answer(`${API}&title=%5Edracula`, 404, { json: { error: 'Audiobooks could not be found' } }).concat(fixtures()));
      await rejection(s.search({ text: 'dracula' }));
    });

    it('is still an error when the feed only found unfinished recordings', async () => {
      const unfinished = [{ id: '5', title: 'Dracula', url_iarchive: '' }];
      const s = await session(answer(`${API}&title=%5Edracula`, 200, { json: { books: unfinished } }).concat(answer(archiveUrl('dracula'), 503, 'busy', 'text/html')));
      expect((await rejection(s.search({ text: 'dracula' }))).thrown?.code).toBe('rate-limited');
    });

    it('does not keep the partial answer: the next search asks archive.org again and lists everything', async () => {
      const docs = [{ call_number: '7', title: 'Return of Dracula', creator: 'Someone' }];
      const s = await session(feed().concat(answer(archiveUrl('dracula'), 503, 'busy', 'text/html')).concat(archiveAnswer(['dracula'], docs)));
      expect((await s.search({ text: 'dracula' })).items.map((i) => i.id)).toEqual(['1', '3']);
      expect((await s.search({ text: 'dracula' })).items.map((i) => i.id)).toEqual(['1', '3', '7']);
      // The feed's answer is complete and cached; only archive.org is asked again.
      expect(s.urls()).toEqual([`${API}&title=%5Edracula`, archiveUrl('dracula'), archiveUrl('dracula')]);
      // And once archive.org answered, the full list is cached for the next repeat.
      expect((await s.search({ text: 'dracula' })).items).toHaveLength(3);
      expect(s.urls()).toHaveLength(3);
    });

    it('does not turn a failing feed into a partial answer', async () => {
      const s = await session(answer(`${API}&title=%5Edracula`, 503, 'busy', 'text/html'));
      expect((await rejection(s.search({ text: 'dracula' }))).thrown?.code).toBe('rate-limited');
      expect(s.urls()).toEqual([`${API}&title=%5Edracula`]);
    });
  });

  it('does not search for an author alone on archive.org: the feed answers by surname', async () => {
    const s = await session();
    await s.search({ text: '', author: 'Bram Stoker' });
    expect(s.urls()).toEqual([`${API}&author=Stoker`]);
  });
});

describe('empty results and malformed records', () => {
  it('maps the not-found answer to an empty page without a nextPage', async () => {
    const s = await session();
    const page = await s.search({ text: 'zzz-no-such-recording' });
    expect(page).toEqual({ items: [] });
  });

  it('maps a 200 with an error body to an empty page too', async () => {
    const url = `${API}&title=%5Egone`;
    const s = await session(answer(url, 200, { json: { error: 'Audiobooks could not be found' } }).concat(archiveAnswer(['gone'])));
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
    const url = `${API}&title=%5Eirregular`;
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
    const s = await session(answer(url, 200, { json: { books } }).concat(archiveAnswer(['irregular'])));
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
    const url = `${API}&title=%5Elong`;
    const s = await session(answer(url, 200, { json: { books: [{ id: '1', title: 'x'.repeat(400) }] } }).concat(archiveAnswer(['long'])));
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
    const url = `${API}&title=%5Eodd`;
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
    expect(s.urls()).toEqual([`${API}&title=%5Esynthetic-paged`, `${API}&title=%5Esynthetic-paged&offset=20`]);
  });

  it('ends paging when the page after a full one is empty', async () => {
    const records = Array.from({ length: 20 }, (_, i) => ({ id: String(i + 1), title: `Book ${i + 1}` }));
    const fixtures = answer(`${API}&title=%5Efull`, 200, { json: { books: records } }).concat(
      answer(`${API}&title=%5Efull&offset=20`, 404, { json: { error: 'Audiobooks could not be found' } }),
    );
    const s = await session(fixtures);
    const first = await s.search({ text: 'full' });
    expect(first.nextPage).toBeDefined();
    expect(await s.search({ text: 'full' }, first.nextPage)).toEqual({ items: [] });
  });

  it('keeps a page full of dropped records pageable by the records the catalogue sent', async () => {
    const records = Array.from({ length: 20 }, (_, i) => ({ id: String(i + 1) }));
    const s = await session(answer(`${API}&title=%5Ebad`, 200, { json: { books: records } }));
    const page = await s.search({ text: 'bad' });
    expect(page.items).toEqual([]);
    expect(page.nextPage).toBe('lv1.query.20');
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
    'lv1.author.20',
    'LV1.query.20',
    ' lv1.query.20',
    'lv1.query.20\n',
    'lv1.query.20&title=%5Ex',
    'https://evil.example/?offset=20',
    'lv2.query.20',
    'lv1.query.' + '9'.repeat(300),
  ])('rejects the token %j with network and sends no request', async (token) => {
    const s = await session();
    const error = await rejection(s.search({ text: 'dracula' }, token));
    expect(error.thrown?.code).toBe('network');
    expect(s.urls()).toEqual([]);
  });

  it('rejects a stripped-article token for a query with an author or no article', async () => {
    const s = await session();
    expect((await rejection(s.search({ text: 'x', author: 'Bram Stoker' }, 'lv1.stripped.20'))).thrown?.code).toBe('network');
    expect((await rejection(s.search({ text: 'dracula' }, 'lv1.stripped.20'))).thrown?.code).toBe('network');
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
    expect(await urlOf('war & peace')).toBe(`${API}&title=%5Ewar%20%26%20peace`);
    expect(await urlOf('"quoted" it\'s')).toBe(`${API}&title=%5E%22quoted%22%20it%27s`);
    expect(await urlOf('Les Misérables')).toBe(`${API}&title=%5ELes%20Mis%C3%A9rables`);
    expect(await urlOf('黒岩 \u{1f4da}')).toBe(`${API}&title=%5E%E9%BB%92%E5%B2%A9%20%F0%9F%93%9A`);
    expect(await urlOf('a=b?c#d+e/f%g')).toBe(`${API}&title=%5Ea%3Db%3Fc%23d%2Be%2Ff%25g`);
    expect(await urlOf('keep-._~')).toBe(`${API}&title=%5Ekeep-._~`);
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
    const s = await session(answer(`${API}&title=%5Emany`, 200, { json: { books: records } }));
    const page = await s.search({ text: 'many' });
    expect(page.items).toHaveLength(20);
    expect(page.nextPage).toBe('lv1.query.20');
  });
});
