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
import { availabilityOf, formatTags, ownedIds, query, signedIn } from './availability.js';
import { STORE_ORIGIN } from './keys.js';
import { marketplace } from './settings.js';
import { throwOnFault, unusable } from './status.js';
import type { BookItem, PageToken, SearchPage, SearchQuery } from '@golpoaudio/plugin-sdk';

interface StoreTitle {
  id?: unknown;
  title?: unknown;
  authors?: unknown;
  narrators?: unknown;
  durationSeconds?: unknown;
  creditEligible?: unknown;
  coverPath?: unknown;
  audioMimeType?: unknown;
}

const isStrings = (v: unknown): v is string[] => Array.isArray(v) && v.every((x) => typeof x === 'string');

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

  const owned = (await signedIn()) ? await ownedIds() : new Set<string>();

  const items: BookItem[] = [];
  for (const raw of body.items as StoreTitle[]) {
    if (raw === null || typeof raw !== 'object' || typeof raw.id !== 'string' || typeof raw.title !== 'string' || !isStrings(raw.authors)) continue;
    const availability = availabilityOf(owned.has(raw.id), raw.creditEligible);
    if (availability === undefined) continue;
    const item: BookItem = { id: raw.id, title: raw.title, authors: raw.authors, availability };
    if (isStrings(raw.narrators)) item.narrators = raw.narrators;
    if (typeof raw.durationSeconds === 'number' && Number.isInteger(raw.durationSeconds) && raw.durationSeconds >= 0) item.durationSeconds = raw.durationSeconds;
    if (typeof raw.coverPath === 'string' && raw.coverPath.startsWith('/')) item.coverUrl = STORE_ORIGIN + raw.coverPath;
    const tags = formatTags(raw.audioMimeType);
    if (tags !== undefined) item.tags = tags;
    items.push(item);
  }
  const result: SearchPage = { items };
  if (typeof body.nextPage === 'string' && body.nextPage !== '') result.nextPage = body.nextPage;
  return result;
}
