// `search`: title and author queries against the LibriVox audiobooks feed and, for words inside a title or an author's
// name, archive.org's advanced search limited to the LibriVox collection (task 7.7, from the tablet run of 2026-12-26).
//
// What the two public APIs can do (recorded 2026-12-26, 20 requests; fixtures/search-partial.json):
// - The feed's `title=` is an EXACT match ("Purcell" finds nothing); `title=^Purcell` is "starts with", ignores case and
//   accents ("^misérables" and "^miserables" agree). It cannot search inside a title (`%grove`, `^.*grove`, `^grove`
//   find nothing), `author=` is an exact surname only (`author=^Stok` finds nothing), and `title=^x&author=y` answers 500.
//   The feed's titles often lack the leading article ("Pleasant Grove", "Misérables, Volume 1"): "A Pleasant Grove" finds nothing.
// - archive.org's `advancedsearch.php` with `collection:librivoxaudio` finds words anywhere in a title or in the creator,
//   ignores case and accents, and every item's `call_number` is its LibriVox id (894 is "Les Misérables, Vol. 1" in both).
//   archive.org is already on the plugin's list (it serves the audio). An item in that collection is a finished recording.
//
// Requests of a first page (3 at most, shared with the response cache): the feed with `title=^<query>`; when that finds
// nothing and the query starts with an article, once more without it; and, when the feed gave fewer than a page,
// archive.org's search for the words. Later pages continue the feed only. Before task 7.7: 1 request, 2 for "first last".
// A failing archive.org request keeps the feed's results (a warning in the log) and is an error only when the feed found nothing.
// Order: exact title, starts with the query, every word in the title, then the author's books; no duplicate id.
import type { BookItem, SearchPage } from '@golpoaudio/plugin-sdk/contracts';
import type { PageToken, SearchQuery } from '@golpoaudio/plugin-sdk/entry-points';
import { type Answer, Client } from './client.js';
import { isUnfinished, toItem } from './records.js';
import { clip, encodeQueryValue, plainText } from './text.js';

const FEED = 'https://librivox.org/api/feed/audiobooks?format=json&extended=1';
const ARCHIVE = 'https://archive.org/advancedsearch.php';
export const PAGE_SIZE = 20;
const MAX_OFFSET = 10_000;
const MAX_WORDS = 8;
const MAX_TITLE = 300;
const MAX_PEOPLE = 20;

/** Leading articles the feed may have left out of a title ("Pleasant Grove" for "A Pleasant Grove"). */
const ARTICLES = new Set(['a', 'an', 'the', 'le', 'la', 'les', 'el', 'los', 'las', 'der', 'die', 'das', 'ein', 'eine', 'il', 'lo', 'gli', 'un', 'une']);

/**
 * What a page token says. It never carries user text, only how the first request was derived from the query
 * (`query`: as the user typed it; `stripped`: without its leading article) and the offset.
 */
type Mode = 'query' | 'stripped';
interface Cursor {
  mode: Mode;
  offset: number;
}

const TOKEN = /^lv1\.(query|stripped)\.([1-9][0-9]{0,4})$/;

// A plugin never throws `plugin-fault`; the nearest of the five codes is `network`, with the detail in the message.
const badToken = () => new host.PluginError('network', 'unknown page token: the catalogue has no such page');

/** Reads a token strictly: a foreign, malformed or out-of-range one is refused and never reaches a URL. */
function parseToken(token: string): Cursor {
  const match = TOKEN.exec(token);
  const offset = match ? Number(match[2]) : 0;
  if (!match || offset % PAGE_SIZE !== 0 || offset > MAX_OFFSET) throw badToken();
  return { mode: match[1] as Mode, offset };
}

/** The catalogue matches authors by surname only: "Bram Stoker" finds nothing, "Stoker" finds the books. */
function surname(name: string): string {
  const [credit = ''] = name.split(','); // "Stoker, Bram" names the surname first
  return credit.trim().split(/\s+/).pop() ?? '';
}

/** Lower case, accents and punctuation gone, single spaces: how titles and queries are compared. */
export function fold(text: string): string {
  return text
    .normalize('NFD')
    .replace(/\p{M}+/gu, '')
    .toLowerCase()
    .replace(/[^\p{L}\p{N}]+/gu, ' ')
    .trim();
}

/** The text without a leading article, or `undefined` when it has none or nothing else. */
export function withoutArticle(text: string): string | undefined {
  const match = /^(\S+)\s+(\S[\s\S]*)$/.exec(text.trim());
  return match !== null && ARTICLES.has(fold(match[1] ?? '')) ? (match[2] ?? '').trim() : undefined;
}

/** The feed request for a page: `title=^<text>` (starts with), or the exact title plus surname when an author is given. */
function feedUrl(query: SearchQuery, { mode, offset }: Cursor): string | undefined {
  const typedAuthor = query.author ?? '';
  let title = query.text.trim();
  if (mode === 'stripped') {
    const rest = typedAuthor === '' ? withoutArticle(title) : undefined;
    if (rest === undefined) throw badToken();
    title = rest;
  }
  const author = surname(typedAuthor);
  if (title === '' && author === '') return undefined;
  let url = `${FEED}&limit=${PAGE_SIZE}`;
  // The feed answers 500 to a starts-with title together with an author, so that pair keeps the exact title.
  if (title !== '') url += `&title=${author === '' ? '%5E' : ''}${encodeQueryValue(title)}`;
  if (author !== '') url += `&author=${encodeQueryValue(author)}`;
  if (offset > 0) url += `&offset=${offset}`;
  return url;
}

/** The words of a text for archive.org: letters and digits only, so they can be quoted without escaping. */
const wordsOf = (text: string): string[] => fold(text).split(' ').filter((w) => w !== '').slice(0, MAX_WORDS);

/** archive.org's search of the LibriVox collection, or `undefined` when there are no words. */
function archiveUrl(query: SearchQuery): string | undefined {
  // A leading article is left out: archive.org's titles keep it ("A Pleasant Grove") and the feed's often do not.
  const titleWords = wordsOf(withoutArticle(query.text) ?? query.text);
  const authorWords = wordsOf(query.author ?? '');
  if (titleWords.length === 0) return undefined; // an author alone is the feed's exact surname search
  const clauses = titleWords.map((w) => (authorWords.length > 0 ? `title:"${w}"` : `(title:"${w}" OR creator:"${w}")`));
  for (const w of authorWords) clauses.push(`creator:"${w}"`);
  const q = `collection:librivoxaudio AND ${clauses.join(' AND ')}`;
  return `${ARCHIVE}?q=${encodeQueryValue(q)}&fl%5B%5D=call_number&fl%5B%5D=title&fl%5B%5D=creator&sort%5B%5D=downloads+desc&rows=${PAGE_SIZE}&output=json`;
}

/** What a feed answer holds: its records, `undefined` for the catalogue's "not found", or `'bad'` for anything else. */
function readBooks(answer: Answer): unknown[] | undefined | 'bad' {
  let body: unknown;
  try {
    body = JSON.parse(answer.body);
  } catch {
    return 'bad';
  }
  const record = typeof body === 'object' && body !== null && !Array.isArray(body) ? (body as Record<string, unknown>) : undefined;
  if (record !== undefined && Array.isArray(record['books'])) return record['books'];
  if (record !== undefined && typeof record['error'] === 'string') return undefined;
  return 'bad';
}

/**
 * One GET to the feed: the list of records, or `undefined` when the catalogue found nothing. Its "not found"
 * answer is an error-shaped body (`{"error": "..."}`, status 404), which is an empty result, not a failure.
 * Statuses 429, 503 and 5xx are mapped by the client; an answer that is not a list is a `network` error.
 */
async function fetchBooks(client: Client, url: string): Promise<unknown[] | undefined> {
  const answer = await client.get(url, (a) => readBooks(a) !== 'bad');
  const books = readBooks(answer);
  if (books === 'bad') throw new host.PluginError('network', `the catalogue answer (status ${answer.status}) is not a list of audiobooks`);
  return books;
}

/** archive.org's answer: its documents, or `'bad'` for anything that is not a search answer. */
function readDocs(answer: Answer): unknown[] | 'bad' {
  try {
    const body: unknown = JSON.parse(answer.body);
    const response = typeof body === 'object' && body !== null ? (body as Record<string, unknown>)['response'] : undefined;
    const docs = typeof response === 'object' && response !== null ? (response as Record<string, unknown>)['docs'] : undefined;
    return Array.isArray(docs) ? docs : 'bad';
  } catch {
    return 'bad';
  }
}

async function fetchDocs(client: Client, url: string): Promise<unknown[]> {
  const answer = await client.get(url, (a) => readDocs(a) !== 'bad');
  const docs = readDocs(answer);
  if (docs === 'bad') throw new host.PluginError('network', `the archive search answer (status ${answer.status}) is not a list of recordings`);
  return docs;
}

const names = (value: unknown): string[] =>
  (Array.isArray(value) ? value : [value]).filter((v): v is string => typeof v === 'string').map((v) => plainText(v)).filter((v) => v !== '').slice(0, MAX_PEOPLE);

/**
 * One archive.org document as a search item: the LibriVox id is the item's `call_number`, so a document without a
 * whole-number one is left out. The item is in the LibriVox collection, hence finished.
 */
function archiveItem(doc: unknown): BookItem | undefined {
  if (typeof doc !== 'object' || doc === null) return undefined;
  const record = doc as Record<string, unknown>;
  const raw = record['call_number'];
  const id = typeof raw === 'number' ? String(raw) : typeof raw === 'string' ? raw.trim() : '';
  const title = typeof record['title'] === 'string' ? plainText(record['title']) : '';
  if (!/^[1-9][0-9]{0,15}$/.test(id) || title === '') return undefined;
  return { id, title: clip(title, MAX_TITLE), authors: names(record['creator']), availability: 'free' };
}

/** 0 exact title, 1 starts with the query, 2 every word of the query in the title, 3 the author's other books. */
function rankOf(item: BookItem, query: SearchQuery): number {
  const typed = fold(query.text);
  if (typed === '') return 3;
  const forms = new Set([typed]);
  const bare = withoutArticle(query.text);
  if (bare !== undefined) forms.add(fold(bare));
  const own = new Set([fold(item.title)]);
  const ownBare = withoutArticle(item.title);
  if (ownBare !== undefined) own.add(fold(ownBare));
  for (const t of own) if (forms.has(t)) return 0;
  for (const t of own) for (const f of forms) if (f !== '' && (t === f || t.startsWith(`${f} `))) return 1;
  const words = new Set(`${[...own].join(' ')}`.split(' '));
  return typed.split(' ').every((w) => words.has(w)) ? 2 : 3;
}

export async function search(query: SearchQuery, page: PageToken): Promise<SearchPage> {
  const first = page === null;
  let cursor: Cursor = first ? { mode: 'query', offset: 0 } : parseToken(page);
  const url = feedUrl(query, cursor);
  const client = new Client(); // one per call: the request cap counts per call

  let records: unknown[] = [];
  if (url !== undefined) records = (await fetchBooks(client, url)) ?? [];
  if (first && url !== undefined && records.length === 0 && (query.author ?? '') === '' && withoutArticle(query.text) !== undefined) {
    cursor = { mode: 'stripped', offset: 0 };
    const stripped = feedUrl(query, cursor);
    if (stripped !== undefined) records = (await fetchBooks(client, stripped)) ?? [];
  }

  const items: BookItem[] = [];
  const seen = new Set<string>();
  let dropped = 0;
  let unfinished = 0;
  for (const record of records.slice(0, PAGE_SIZE)) {
    const item = toItem(record);
    // An unfinished recording has no archive item yet and cannot be downloaded: the contract has no "not available"
    // marker for an item, so it is left out of the results.
    if (item !== undefined && isUnfinished(record)) {
      unfinished += 1;
      continue;
    }
    if (item === undefined || seen.has(item.id)) {
      dropped += 1;
      continue;
    }
    seen.add(item.id);
    items.push(item);
  }
  if (unfinished > 0) host.log.info(`left out ${unfinished} unfinished recording(s) with no archive item`, { unfinished });
  if (dropped > 0) host.log.warn(`dropped ${dropped} malformed or repeated record(s) from a catalogue page`, { dropped });

  // Words inside a title or an author's name: only the feed's first page can lack them, and only when it is not full.
  const searchUrl = first && records.length < PAGE_SIZE ? archiveUrl(query) : undefined;
  if (searchUrl !== undefined) {
    let docs: unknown[] = [];
    try {
      docs = (await fetchDocs(client, searchUrl)).slice(0, PAGE_SIZE);
    } catch (error) {
      // What the feed found is kept; with nothing from the feed, "could not look" stays an error, never an empty list.
      // Only a failure of the request itself counts (network or rate-limited, as the client and the host name it);
      // anything else propagates. Nothing is cached for this case: the client writes an answer to the cache only after
      // a usable one, so the failed request left no entry, and the next search asks archive.org again.
      const code = typeof error === 'object' && error !== null ? (error as { code?: unknown }).code : undefined;
      if (items.length === 0 || (code !== 'network' && code !== 'rate-limited')) throw error;
      host.log.warn('the archive.org search failed, so only the LibriVox catalogue results are shown', { code: String(code) });
    }
    for (const doc of docs) {
      const item = archiveItem(doc);
      if (item !== undefined && !seen.has(item.id)) {
        seen.add(item.id);
        items.push(item);
      }
    }
  }

  const ranked = items
    .map((item, index) => ({ item, index, rank: rankOf(item, query) }))
    .sort((a, b) => a.rank - b.rank || a.index - b.index)
    .map((r) => r.item)
    .slice(0, PAGE_SIZE);

  // A full feed page means there may be more; asking for it finds out (an empty answer ends paging).
  if (records.length < PAGE_SIZE) return { items: ranked };
  return { items: ranked, nextPage: `lv1.${cursor.mode}.${cursor.offset + PAGE_SIZE}` };
}
