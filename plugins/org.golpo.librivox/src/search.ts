// `search`: title and author queries against the LibriVox audiobooks feed, with an opaque paging token.
import type { BookItem, SearchPage } from '@golpo/plugin-sdk/contracts';
import type { PageToken, SearchQuery } from '@golpo/plugin-sdk/entry-points';
import { toItem } from './records.js';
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

const badToken = () => new host.PluginError('plugin-fault', 'unknown page token');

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

/**
 * One GET to the feed: the list of records, or `undefined` when the catalogue found nothing. Its "not found"
 * answer is an error-shaped body (`{"error": "..."}`, status 404), which is an empty result, not a failure.
 */
async function fetchBooks(url: string): Promise<unknown[] | undefined> {
  const res = await host.fetch(url, { responseType: 'text' });
  let body: unknown;
  try {
    body = JSON.parse(res.body);
  } catch {
    body = undefined;
  }
  const record = typeof body === 'object' && body !== null && !Array.isArray(body) ? (body as Record<string, unknown>) : undefined;
  if (record !== undefined && Array.isArray(record['books'])) return record['books'];
  if (record !== undefined && typeof record['error'] === 'string') return undefined;
  // Mapping real failures (status, retry hints, offline) belongs to REF-205; until then anything else is refused.
  if (res.status >= 500) throw new host.PluginError('network', `the catalogue answered ${res.status}`);
  throw new host.PluginError('plugin-fault', 'the catalogue answer is not a list of audiobooks');
}

/** A text-only query of several words may be "first last" of an author: worth one more request when no title matches. */
function mayBeAuthor(query: SearchQuery): boolean {
  return (query.author ?? '') === '' && /\S\s+\S/.test(query.text);
}

export async function search(query: SearchQuery, page: PageToken): Promise<SearchPage> {
  let cursor: Cursor = page === null ? { mode: 'query', offset: 0 } : parseToken(page);
  const url = requestUrl(query, cursor);
  if (url === undefined) return { items: [] };

  let books = await fetchBooks(url);
  if (books === undefined && page === null && mayBeAuthor(query)) {
    cursor = { mode: 'author', offset: 0 };
    const byAuthor = requestUrl(query, cursor);
    if (byAuthor !== undefined) books = await fetchBooks(byAuthor);
  }
  const records = books ?? [];

  const items: BookItem[] = [];
  const seen = new Set<string>();
  let dropped = 0;
  for (const record of records.slice(0, PAGE_SIZE)) {
    const item = toItem(record);
    if (item === undefined || seen.has(item.id)) {
      dropped += 1;
      continue;
    }
    seen.add(item.id);
    items.push(item);
  }
  if (dropped > 0) host.log.warn(`dropped ${dropped} malformed or repeated record(s) from a catalogue page`, { dropped });

  // A full page means there may be more; asking for it finds out (an empty answer ends paging).
  if (records.length < PAGE_SIZE) return { items };
  return { items, nextPage: `lv1.${cursor.mode}.${cursor.offset + PAGE_SIZE}` };
}
