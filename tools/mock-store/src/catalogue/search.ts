import { createHash } from 'node:crypto';
import { HttpError } from '../http/errors.ts';
import type { CatalogueTitle } from '../state/catalogue-seed.ts';

/** Paging limits of `GET /v1/titles`. */
export const DEFAULT_LIMIT = 20;
export const MAX_LIMIT = 50;
export const MAX_QUERY_LENGTH = 200;
export const MAX_TOKEN_LENGTH = 512;

/** Lower-case, accent-free, punctuation turned into single spaces: "Brontë, C." and "bronte c" agree. */
export function normalise(text: string): string {
  return text
    .normalize('NFKD')
    .replace(/\p{M}+/gu, '')
    .toLowerCase()
    .replace(/[^\p{L}\p{N}]+/gu, ' ')
    .trim();
}

export interface SearchRequest {
  readonly query: string;
  readonly marketplace: string;
  readonly limit: number;
  readonly offset: number;
}

export interface SearchPage {
  readonly total: number;
  readonly items: readonly CatalogueTitle[];
  readonly nextPageToken: string | undefined;
}

/** Every whitespace-separated word of the query must occur in the title or an author (accent and case blind). */
export function matches(title: CatalogueTitle, tokens: readonly string[]): boolean {
  const haystack = normalise(`${title.title} ${title.authors.join(' ')}`);
  return tokens.every((t) => haystack.includes(t));
}

/** Catalogue order: by normalised title, then id. Stable for any given seed. */
function byTitle(a: CatalogueTitle, b: CatalogueTitle): number {
  const x = normalise(a.title);
  const y = normalise(b.title);
  return x < y ? -1 : x > y ? 1 : a.id < b.id ? -1 : a.id > b.id ? 1 : 0;
}

function fingerprint(query: string, marketplace: string): string {
  return createHash('sha256').update(`${marketplace}\n${normalise(query)}`).digest('hex').slice(0, 16);
}

/** The next-page token is opaque to clients: base64url of version, offset and a fingerprint of the search. */
export function encodePageToken(query: string, marketplace: string, offset: number): string {
  return Buffer.from(JSON.stringify({ v: 1, o: offset, f: fingerprint(query, marketplace) }), 'utf8').toString('base64url');
}

const invalidToken = (): HttpError => new HttpError(400, 'invalid-page-token', 'the page token is not valid for this search');

/** Returns the offset a token names, or throws 400 `invalid-page-token` (malformed, other search, out of range). */
export function decodePageToken(token: string, query: string, marketplace: string, total: number): number {
  if (token.length === 0 || token.length > MAX_TOKEN_LENGTH || !/^[A-Za-z0-9_-]+$/.test(token)) throw invalidToken();
  let value: unknown;
  try {
    value = JSON.parse(Buffer.from(token, 'base64url').toString('utf8'));
  } catch {
    throw invalidToken();
  }
  if (typeof value !== 'object' || value === null) throw invalidToken();
  const { v, o, f } = value as Record<string, unknown>;
  if (v !== 1 || typeof o !== 'number' || !Number.isInteger(o) || o < 1 || o >= total) throw invalidToken();
  if (f !== fingerprint(query, marketplace)) throw invalidToken();
  return o;
}

export function search(titles: readonly CatalogueTitle[], request: SearchRequest): SearchPage {
  const tokens = normalise(request.query).split(' ').filter((t) => t.length > 0);
  const found = titles
    .filter((t) => t.marketplaces.includes(request.marketplace) && matches(t, tokens))
    .sort(byTitle);
  const items = found.slice(request.offset, request.offset + request.limit);
  const next = request.offset + items.length;
  return {
    total: found.length,
    items,
    nextPageToken: next < found.length ? encodePageToken(request.query, request.marketplace, next) : undefined,
  };
}

/** Number of matches without paging; used to validate a token before the offset is known. */
export function countMatches(titles: readonly CatalogueTitle[], query: string, marketplace: string): number {
  const tokens = normalise(query).split(' ').filter((t) => t.length > 0);
  return titles.filter((t) => t.marketplaces.includes(marketplace) && matches(t, tokens)).length;
}
