// acquire of the mock store plugin: spends exactly one credit per confirmed call, never more. The only entry point
// that calls the purchase endpoint (POST /v1/purchases).
//
// The host's confirmation token (third argument, `confirmationToken`) is the store's Idempotency-Key on every request
// of the purchase, so a repeat with the same token is replayed by the store and never charges twice. That includes
// the token manager's one resend after a 401 (tokens.ts), which sends the identical request with the same key.
//
// Order of one call:
//   1. Method and token checks, with no request: a method other than credit, or a token that is missing, empty, not
//      a string or not a valid idempotency key (16 to 128 of A-Za-z0-9._~-), rejects with not-entitled.
//   2. Signed out (no refresh token): auth-required, with no request.
//   3. Ownership check, GET /v1/library/<id>, for every token this runtime has not sent yet: a title already owned
//      (bought on another device, or by an earlier call whose answer was lost) resolves owned with no purchase
//      request. This is the check before a retry: the host's retry after a failure always carries a new token. A
//      repeat of a token already sent skips the check and resends the identical purchase, which the store replays
//      (so a repeated call sends the same charging request, as the SDK's conformance check expects).
//   4. One purchase request. Attempt policy: one purchase request per call (plus the token manager's resend after a
//      401, same key). When the outcome is unknown (a transport failure or timeout after the request left, or a
//      5xx), the call rejects with network and does not resend: the host reads the balance after every acquire
//      (a charge is then an explained drop), and the user's retry is a new confirmation that goes through step 3,
//      which finds the title owned when the lost request had succeeded.
//
// Error mapping (owner decision of 2026-12-15: host API reasons are not extended; a plugin sets only cancelled and
// not-found and never throws plugin-fault; the detail is in the message only):
//   no or invalid confirmation token (spec "missing-confirmation")  not-entitled, no reason
//   method other than credit                                         not-entitled, no reason
//   402 insufficient-credits                                         not-entitled, no reason
//   422 not-credit-eligible                                          not-entitled, no reason
//   404 title-not-found or title-not-available                       not-entitled, reason not-found
//   409 already-owned                                                resolves owned (nothing is charged)
//   429                                                              rate-limited with retryAfterSeconds
//   5xx, a transport failure, any other answer                       network (as the host made it for transport)
// No message and no log entry carries the confirmation token or any other token; this file writes no log at all.
import { STORAGE_KEYS, STORE_ORIGIN } from './keys.js';
import { marketplace } from './settings.js';
import { throwOnFault, unusable } from './status.js';
import { authorisedFetch } from './tokens.js';
import type { AcquireResult } from '@golpoaudio/plugin-sdk';

/** The store's Idempotency-Key format (tools/mock-store README, Purchases). The host's token is 22 base64url characters. */
const IDEMPOTENCY_KEY = /^[A-Za-z0-9._~-]{16,128}$/;
/** The marketplace the store assumes when the purchase names none: the body stays {titleId, method} for it. */
const STORE_DEFAULT_MARKETPLACE = 'us';
/** Tokens this runtime has sent a purchase with (memory only, never storage), so a repeat skips the check. Bounded. */
const MAX_SENT_TOKENS = 32;
const sentTokens: string[] = [];

const notEntitled = (detail: string): Error => new host.PluginError('not-entitled', detail);
const notFound = (): Error => new host.PluginError('not-entitled', 'The store has no such title for sale', { reason: 'not-found' });
const OWNED: AcquireResult = { status: 'owned' };

function tokenOf(options: unknown): string | undefined {
  if (options === null || typeof options !== 'object') return undefined;
  const token = (options as { confirmationToken?: unknown }).confirmationToken;
  return typeof token === 'string' && IDEMPOTENCY_KEY.test(token) ? token : undefined;
}

function remember(token: string): void {
  if (sentTokens.includes(token)) return;
  sentTokens.push(token);
  if (sentTokens.length > MAX_SENT_TOKENS) sentTokens.shift();
}

/** True when the account owns the title, false when not; rejects for an unknown title and for store failures. */
async function owns(id: string): Promise<boolean> {
  const answer = await authorisedFetch(STORE_ORIGIN + '/v1/library/' + encodeURIComponent(id), { method: 'GET', responseType: 'json' });
  if (answer.status === 200) return true;
  if (answer.status === 403) return false;
  if (answer.status === 404) throw notFound();
  throwOnFault(answer, 'the ownership check');
  throw unusable(answer, 'the ownership check');
}

export async function acquire(id: string, method: string, options?: unknown): Promise<AcquireResult> {
  if (method !== 'credit') throw notEntitled('Only credit acquisition is supported');
  const token = tokenOf(options);
  if (token === undefined) throw notEntitled('No usable spend confirmation was given: nothing was charged');

  const refresh = await host.secureStorage.get(STORAGE_KEYS.refreshToken);
  if (refresh === null || refresh === '') throw new host.PluginError('auth-required', 'Signed out: sign in again');

  if (!sentTokens.includes(token) && (await owns(id))) return OWNED;

  const market = await marketplace();
  const body: Record<string, string> = { titleId: id, method: 'credit' };
  if (market !== STORE_DEFAULT_MARKETPLACE) body.marketplace = market;
  remember(token); // before the request: once it may have left, a repeat must resend it unchanged
  const answer = await authorisedFetch(STORE_ORIGIN + '/v1/purchases', {
    method: 'POST',
    headers: { 'content-type': 'application/json', 'idempotency-key': token },
    body: JSON.stringify(body),
    responseType: 'json',
  });

  const error = (answer.body as { error?: unknown } | null)?.error;
  if (answer.status === 200 || answer.status === 201) return OWNED;
  if (answer.status === 409 && error === 'already-owned') return OWNED;
  if (answer.status === 402) throw notEntitled('The account does not have enough credits: nothing was charged');
  if (answer.status === 422) throw notEntitled('This title cannot be acquired with a credit');
  if (answer.status === 404) throw notFound();
  if (answer.status >= 500) {
    throw new host.PluginError('network', 'The store failed to answer the purchase request (status ' + answer.status + '): the outcome is unknown, a retry checks the library first');
  }
  throwOnFault(answer, 'the purchase request');
  throw unusable(answer, 'the purchase request');
}
