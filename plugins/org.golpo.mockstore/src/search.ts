// search of the mock store plugin: the catalogue of the configured marketplace, with the availability this account
// sees, and never a price (the store has no price field; a title is acquired with one credit when it is
// credit-eligible).
//
// The catalogue is public: GET /v1/titles is sent as a plain request, without a token, signed in or not. Availability:
//  - signed out (no refresh token in secure storage): nothing is owned, so a credit-eligible title is { credits: 1 };
//  - signed in: a title in the account's library is 'owned', a credit-eligible one is { credits: 1 }, and a title
//    that is neither is not available to this account and is omitted. The library is read through authorisedFetch.
// Either way a title that is not credit-eligible and not owned is omitted.
//
// Paging: the store's own opaque nextPage token (at most 512 characters) is passed through as nextPage and sent back
// as pageToken. A token the store rejects (400) is network with no reason, as every status this entry point does not
// handle (see status.ts); there is no other plugin error for it.
import { STORAGE_KEYS, STORE_ORIGIN } from './keys.js';
import { marketplace } from './settings.js';
import { throwOnFault, unusable } from './status.js';
import { authorisedFetch } from './tokens.js';
import type { BookItem, PageToken, SearchPage, SearchQuery } from '@golpo/plugin-sdk';

/** The library is read page by page until it ends; this bounds the requests of one search. */
const MAX_LIBRARY_PAGES = 10;

interface StoreTitle {
  id?: unknown;
  title?: unknown;
  authors?: unknown;
  narrators?: unknown;
  durationSeconds?: unknown;
  creditEligible?: unknown;
  coverPath?: unknown;
}

const isStrings = (v: unknown): v is string[] => Array.isArray(v) && v.every((x) => typeof x === 'string');

function query(params: Record<string, string | undefined>): string {
  const parts: string[] = [];
  for (const [k, v] of Object.entries(params)) if (v !== undefined) parts.push(encodeURIComponent(k) + '=' + encodeURIComponent(v));
  return parts.join('&');
}

/** The ids of every title the signed-in account owns. */
async function ownedIds(): Promise<Set<string>> {
  const owned = new Set<string>();
  let token: string | undefined;
  for (let i = 0; i < MAX_LIBRARY_PAGES; i += 1) {
    const answer = await authorisedFetch(STORE_ORIGIN + '/v1/library' + (token === undefined ? '' : '?' + query({ pageToken: token })), {
      method: 'GET',
      responseType: 'json',
    });
    throwOnFault(answer, 'the library request');
    const body = answer.body as { items?: unknown; nextPage?: unknown } | null;
    if (answer.status !== 200 || body === null || typeof body !== 'object' || !Array.isArray(body.items)) throw unusable(answer, 'the library request');
    for (const item of body.items as { titleId?: unknown }[]) if (item !== null && typeof item === 'object' && typeof item.titleId === 'string') owned.add(item.titleId);
    if (typeof body.nextPage !== 'string' || body.nextPage === '') break;
    token = body.nextPage;
  }
  return owned;
}

export async function search(q: SearchQuery, page: PageToken): Promise<SearchPage> {
  const words = [q.text, q.author].filter((w): w is string => typeof w === 'string' && w !== '').join(' ');
  const answer = await host.fetch(
    STORE_ORIGIN +
      '/v1/titles?' +
      query({ marketplace: await marketplace(), q: words === '' ? undefined : words, pageToken: page === null ? undefined : page }),
    { method: 'GET', responseType: 'json' },
  );
  throwOnFault(answer, 'the catalogue request');
  const body = answer.body as { items?: unknown; nextPage?: unknown } | null;
  if (answer.status !== 200 || body === null || typeof body !== 'object' || !Array.isArray(body.items)) throw unusable(answer, 'the catalogue request');

  const refresh = await host.secureStorage.get(STORAGE_KEYS.refreshToken);
  const owned = refresh === null || refresh === '' ? new Set<string>() : await ownedIds();

  const items: BookItem[] = [];
  for (const raw of body.items as StoreTitle[]) {
    if (raw === null || typeof raw !== 'object' || typeof raw.id !== 'string' || typeof raw.title !== 'string' || !isStrings(raw.authors)) continue;
    const availability = owned.has(raw.id) ? 'owned' : raw.creditEligible === true ? { credits: 1 } : undefined;
    if (availability === undefined) continue;
    const item: BookItem = { id: raw.id, title: raw.title, authors: raw.authors, availability };
    if (isStrings(raw.narrators)) item.narrators = raw.narrators;
    if (typeof raw.durationSeconds === 'number' && Number.isInteger(raw.durationSeconds) && raw.durationSeconds >= 0) item.durationSeconds = raw.durationSeconds;
    if (typeof raw.coverPath === 'string' && raw.coverPath.startsWith('/')) item.coverUrl = STORE_ORIGIN + raw.coverPath;
    items.push(item);
  }
  const result: SearchPage = { items };
  if (typeof body.nextPage === 'string' && body.nextPage !== '') result.nextPage = body.nextPage;
  return result;
}
