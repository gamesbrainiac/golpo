// `search`: title and author queries against the LibriVox audiobooks feed, with an opaque paging token.
import type { BookItem, SearchPage } from '@golpoaudio/plugin-sdk/contracts';
import type { PageToken, SearchQuery } from '@golpoaudio/plugin-sdk/entry-points';
import { type Answer, Client } from './client.js';
import { isUnfinished, toItem } from './records.js';
import { encodeQueryValue } from './text.js';

const FEED = 'https://librivox.org/api/feed/audiobooks?format=json&extended=1';
export const PAGE_SIZE = 20;
const MAX_OFFSET = 10_000;

/**
 * What a page token says. It never carries user text, only how the first request was derived from the query
 * (`query`: as the user typed it; `author`: the text re-read as an author's surname) and the offset.
 */
type Mode = 'query' | 'author';
interface Cursor {
  mode: Mode;
  offset: number;
}

const TOKEN = /^lv1\.(query|author)\.([1-9][0-9]{0,4})$/;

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

/** The request for a page of a query, or `undefined` when the query holds nothing to search for. */
function requestUrl(query: SearchQuery, { mode, offset }: Cursor): string | undefined {
  const typedAuthor = query.author ?? '';
  let title = query.text;
  let author = surname(typedAuthor);
  if (mode === 'author') {
    // The text, re-read as an author's name: only a text-only query can have been derived this way.
    if (typedAuthor !== '') throw badToken();
    author = surname(query.text);
    title = '';
  }
  if (title === '' && author === '') return undefined;
  let url = `${FEED}&limit=${PAGE_SIZE}`;
  if (title !== '') url += `&title=${encodeQueryValue(title)}`;
  if (author !== '') url += `&author=${encodeQueryValue(author)}`;
  if (offset > 0) url += `&offset=${offset}`;
  return url;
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

/** A text-only query of several words may be "first last" of an author: worth one more request when no title matches. */
function mayBeAuthor(query: SearchQuery): boolean {
  return (query.author ?? '') === '' && /\S\s+\S/.test(query.text);
}

export async function search(query: SearchQuery, page: PageToken): Promise<SearchPage> {
  let cursor: Cursor = page === null ? { mode: 'query', offset: 0 } : parseToken(page);
  const url = requestUrl(query, cursor);
  if (url === undefined) return { items: [] };

  const client = new Client(); // one per call: the request cap counts per call
  let books = await fetchBooks(client, url);
  if (books === undefined && page === null && mayBeAuthor(query)) {
    cursor = { mode: 'author', offset: 0 };
    const byAuthor = requestUrl(query, cursor);
    if (byAuthor !== undefined) books = await fetchBooks(client, byAuthor);
  }
  const records = books ?? [];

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

  // A full page means there may be more; asking for it finds out (an empty answer ends paging).
  if (records.length < PAGE_SIZE) return { items };
  return { items, nextPage: `lv1.${cursor.mode}.${cursor.offset + PAGE_SIZE}` };
}
