import type { IncomingMessage } from 'node:http';
import { DOWNLOAD_PREFIX } from '../content/index.ts';
import { activeFault, trigger } from '../faults.ts';
import type { Store } from '../state/store.ts';
import { peekAccountId } from './bearer.ts';
import { HttpError } from './errors.ts';

/** True for the store's API (`/v1/...`) except the signed download URLs, which only `corrupt-file` touches. */
export function isApiPath(pathname: string): boolean {
  return pathname.startsWith('/v1/') && !pathname.startsWith(`${DOWNLOAD_PREFIX}/`);
}

const sleep = (ms: number): Promise<void> => new Promise((resolve) => setTimeout(resolve, ms));

/**
 * The `slow-response` and `rate-limit` faults, applied by the service to every `/v1/` API request (not the
 * signed downloads, not `/oauth/*`, not `/admin/*`) after the route is matched and before its handler runs, so a
 * faulted request changes no state and is never charged. A per-account fault applies to requests that carry
 * a valid bearer token of that account (an unauthenticated or invalid request is only subject to global faults and
 * gets its normal 401 from the handler otherwise); the account's fault wins over a global one of the same kind.
 * Slow first (the delay is a timer, so other requests are not blocked), then 429. Nothing marks the answer as a
 * fault: it is the plain error body with `Retry-After`.
 */
export async function applyApiFaults(store: Pick<Store, 'state' | 'clock'>, req: IncomingMessage, pathname: string): Promise<void> {
  if (store.state.faults.length === 0 || !isApiPath(pathname)) return;
  const accountId = peekAccountId(store, req);
  const slow = activeFault(store.state, 'slow-response', accountId);
  if (slow) {
    trigger(store.state, slow);
    await sleep(slow.delayMs ?? 0);
  }
  // Faults may have been changed through the admin interface during the delay: look again.
  const limited = activeFault(store.state, 'rate-limit', accountId);
  if (limited) {
    trigger(store.state, limited);
    throw new HttpError(429, 'rate-limited', 'too many requests; retry later', { 'retry-after': String(limited.retryAfterSeconds ?? 1) });
  }
}
