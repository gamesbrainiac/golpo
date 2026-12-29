// What this account sees of a title, shared by search and getDetails so the two always agree: signed out nothing is
// owned; signed in, a title in the account's library is 'owned'; a credit-eligible one that is not owned is
// { credits: 1 }; a title that is neither is not available to this account (search omits it, getDetails rejects it).
// The library is read through authorisedFetch (the token manager), never with a hand-built Authorization header.
import { STORAGE_KEYS, STORE_ORIGIN } from './keys.js';
import { throwOnFault, unusable } from './status.js';
import { authorisedFetch } from './tokens.js';
import type { Availability } from '@golpoaudio/plugin-sdk';

/** The library is read page by page until it ends; this bounds the requests of one call. */
const MAX_LIBRARY_PAGES = 10;

export function query(params: Record<string, string | undefined>): string {
  const parts: string[] = [];
  for (const [k, v] of Object.entries(params)) if (v !== undefined) parts.push(encodeURIComponent(k) + '=' + encodeURIComponent(v));
  return parts.join('&');
}

/** True when a refresh token is in secure storage (the plugin's own notion of signed in). */
export async function signedIn(): Promise<boolean> {
  const refresh = await host.secureStorage.get(STORAGE_KEYS.refreshToken);
  return refresh !== null && refresh !== '';
}

/** The ids of every title the signed-in account owns. */
export async function ownedIds(): Promise<Set<string>> {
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

/** The availability of one title for this account, or undefined when the account cannot get it. */
export function availabilityOf(owned: boolean, creditEligible: unknown): Availability | undefined {
  return owned ? 'owned' : creditEligible === true ? { credits: 1 } : undefined;
}

/** The tag for the audio format the store states for a title (`audioMimeType`); a format it does not state or we do not know gets none. */
export function formatTags(audioMimeType: unknown): string[] | undefined {
  return audioMimeType === 'audio/mpeg' ? ['MP3'] : undefined;
}
