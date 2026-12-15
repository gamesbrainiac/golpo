// getAccount of the mock store plugin: the signed-in flag, display name, credit balance and owned count, read live
// from GET /v1/account through the token manager (never a hand-built Authorization header).
//
// Signed out (no refresh token in secure storage): resolves { signedIn: false } with no request and no throw. A
// session the store no longer accepts is the token manager's auth-required (tokens wiped), which propagates.
//
// Status mapping of this entry point (owner decision of 2026-12-15: a plugin never throws plugin-fault and sets only
// the reasons cancelled and not-found): 429 is rate-limited with retryAfterSeconds from Retry-After; 5xx, any other
// status and an answer that cannot be read are network with no reason, the detail in the message.
import { STORAGE_KEYS, STORE_ORIGIN } from './keys.js';
import { authorisedFetch } from './tokens.js';
import type { AccountSummary } from '@golpo/plugin-sdk';

const MAX_NAME_CODE_POINTS = 200;

function isCount(v: unknown): v is number {
  return typeof v === 'number' && Number.isInteger(v) && v >= 0;
}

export async function getAccount(): Promise<AccountSummary> {
  const refresh = await host.secureStorage.get(STORAGE_KEYS.refreshToken);
  if (refresh === null || refresh === '') return { signedIn: false };

  const answer = await authorisedFetch(STORE_ORIGIN + '/v1/account', { method: 'GET', responseType: 'json' });
  if (answer.status === 429) {
    const after = Number(answer.headers['retry-after']);
    throw new host.PluginError('rate-limited', 'The store is rate limiting account reads', {
      retryAfterSeconds: Number.isFinite(after) && after >= 0 ? Math.ceil(after) : undefined,
    });
  }
  if (answer.status >= 500) throw new host.PluginError('network', 'The store failed to answer the account request (status ' + answer.status + ')');
  const body = answer.body as { displayName?: unknown; credits?: unknown; ownedCount?: unknown } | null;
  if (answer.status !== 200 || body === null || typeof body !== 'object' || !isCount(body.credits)) {
    throw new host.PluginError('network', 'The store sent an unusable account answer (status ' + answer.status + ')');
  }
  const summary: AccountSummary = { signedIn: true, creditBalance: body.credits };
  if (typeof body.displayName === 'string') summary.displayName = Array.from(body.displayName).slice(0, MAX_NAME_CODE_POINTS).join('');
  if (isCount(body.ownedCount)) summary.ownedCount = body.ownedCount;
  return summary;
}
