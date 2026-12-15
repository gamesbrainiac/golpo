// Token manager of the mock store plugin: every authenticated request of every entry point goes through
// `authorisedFetch`. It reads the access token from secure storage, refreshes when the token is expired or about to
// expire or when the store answers 401, retries the request exactly once after a refresh, and otherwise rejects with
// auth-required.
//
// Single flight: one refresh promise per runtime (`inflight`). Callers that need a refresh while one runs await that
// same promise, so one burst sends one refresh request. The promise is cleared when it settles, success or failure.
//
// Rotation safety: the store rotates the refresh token on every refresh, so the old one is spent the moment the
// answer is sent. The new one is written to secure storage BEFORE the new access token is returned to any caller.
// Write order: refresh_token, access_token, access_expires_at (the same as sign-in). A crash after the first write
// leaves the new refresh token with an old access token that the next call finds stale (expired, or 401) and
// replaces by one refresh with the new refresh token; a crash after the second leaves a good pair with an old expiry,
// which costs one redundant refresh. No order leaves only a spent refresh token.
//
// Failure policy (owner decision of 2026-12-15: a plugin never throws plugin-fault and sets only reasons cancelled
// and not-found): a refresh the store rejects (400 or 401, e.g. invalid_grant) wipes the three keys and rejects with
// auth-required and no reason. A transport failure during refresh wipes nothing and propagates as the host made it.
// No token appears in a log or in any error message.
import { CLIENT_ID, STORAGE_KEYS, STORE_ORIGIN } from './keys.js';

/** Refresh when the access token has less than this left (milliseconds), so a request never starts on a dying token. */
export const EXPIRY_SKEW_MS = 30_000;

/** What `host.fetch` takes (method, headers, body, responseType, ...). */
type FetchInit = NonNullable<Parameters<typeof host.fetch>[1]>;
type FetchResult = Awaited<ReturnType<typeof host.fetch>>;

let inflight: Promise<string> | null = null;

/**
 * Session generation. Sign-out bumps it (`endSession`); a refresh remembers the value it started under and writes its
 * rotated pair only while the value is unchanged, so a refresh that was in flight when the user signed out can never
 * put tokens back after the wipe.
 */
let generation = 0;

/** Marks every refresh now in flight as stale: it will not persist anything. Call before the revoke and the wipe. */
export function endSession(): void {
  generation += 1;
}

/** Resolves once the refresh in flight (if any) has settled, whatever its outcome. */
export async function settleRefresh(): Promise<void> {
  if (inflight !== null) await inflight.then(() => undefined, () => undefined);
}

function authRequired(detail: string): Error {
  return new host.PluginError('auth-required', detail);
}

function form(params: Record<string, string>): string {
  return Object.keys(params)
    .map((k) => encodeURIComponent(k) + '=' + encodeURIComponent(params[k] as string))
    .join('&');
}

export async function wipe(): Promise<void> {
  for (const key of Object.values(STORAGE_KEYS)) {
    try {
      await host.secureStorage.remove(key);
    } catch {
      // best effort: the caller is already failing
    }
  }
}

/** True when the stored expiry (epoch ms string) is missing, unreadable or within the skew of now. */
function expired(expiresAt: string | null): boolean {
  if (expiresAt === null || !/^[0-9]{1,16}$/.test(expiresAt)) return true;
  return Number(expiresAt) - EXPIRY_SKEW_MS <= Date.now();
}

/** One refresh round trip; persists the rotated pair; returns the new access token. */
async function refreshOnce(stale: string | null): Promise<string> {
  const started = generation;
  const refresh = await host.secureStorage.get(STORAGE_KEYS.refreshToken);
  if (refresh === null || refresh === '') throw authRequired('Signed out: sign in again');
  // Another call may have refreshed between this caller's read and now: use that pair, send nothing.
  const current = await host.secureStorage.get(STORAGE_KEYS.accessToken);
  if (current !== null && current !== '' && current !== stale && !expired(await host.secureStorage.get(STORAGE_KEYS.accessExpiresAt))) {
    return current;
  }

  // A transport failure rejects here as the host made it; the tokens stay as they are.
  const answer = await host.fetch(STORE_ORIGIN + '/oauth/token', {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: form({ grant_type: 'refresh_token', refresh_token: refresh, client_id: CLIENT_ID }),
    responseType: 'json',
  });
  if (answer.status === 400 || answer.status === 401) {
    await wipe();
    throw authRequired('The store no longer accepts this sign-in: sign in again');
  }
  const body = answer.body as { access_token?: unknown; refresh_token?: unknown; expires_in?: unknown } | null;
  if (answer.status === 429) {
    const after = Number(answer.headers['retry-after']);
    throw new host.PluginError('rate-limited', 'The store is rate limiting token refreshes', { retryAfterSeconds: Number.isFinite(after) && after >= 0 ? Math.ceil(after) : undefined });
  }
  if (answer.status >= 500) throw new host.PluginError('network', 'The store failed to refresh the sign-in (status ' + answer.status + ')');
  const access = body !== null && typeof body === 'object' ? body.access_token : undefined;
  const rotated = body !== null && typeof body === 'object' ? body.refresh_token : undefined;
  if (answer.status !== 200 || typeof access !== 'string' || access === '' || typeof rotated !== 'string' || rotated === '') {
    // The store may have spent the old refresh token while sending nothing usable: nothing can be recovered.
    await wipe();
    throw authRequired('The store sent no usable tokens (status ' + answer.status + '): sign in again');
  }
  const lifetime = typeof body?.expires_in === 'number' && body.expires_in > 0 ? body.expires_in : 900;

  // Sign-out ran while the request was in flight: it wins, nothing is written (the store family is revoked by it).
  if (generation !== started) throw authRequired('Signed out: sign in again');
  try {
    await host.secureStorage.set(STORAGE_KEYS.refreshToken, rotated); // first: the old one is spent
    await host.secureStorage.set(STORAGE_KEYS.accessToken, access);
    await host.secureStorage.set(STORAGE_KEYS.accessExpiresAt, String(Date.now() + lifetime * 1000));
    if (generation !== started) {
      // Sign-out began during the writes: undo them (signOut also wipes again once this refresh has settled).
      await wipe();
      throw authRequired('Signed out: sign in again');
    }
  } catch (error) {
    await wipe();
    throw error;
  }
  return access;
}

/** The single in-flight refresh: callers during a refresh share its promise. `stale` is the access token the caller found bad. */
function refresh(stale: string | null): Promise<string> {
  if (inflight !== null) return inflight;
  const run = (async () => {
    try {
      return await refreshOnce(stale);
    } finally {
      inflight = null; // cleared on success and on failure
    }
  })();
  inflight = run;
  return run;
}

function send(url: string, init: FetchInit, access: string): Promise<FetchResult> {
  return host.fetch(url, { ...init, headers: { ...(init.headers ?? {}), authorization: 'Bearer ' + access } });
}

/**
 * An authenticated request to the store. Resolves with the store's answer (any status except an unrecoverable 401);
 * rejects with auth-required when signed out (no request is sent), when the refresh is rejected (tokens wiped), or
 * when the retry after a successful refresh is still answered 401. The caller maps other statuses.
 */
export async function authorisedFetch(url: string, init: FetchInit = {}): Promise<FetchResult> {
  const [token, refreshToken, expiresAt] = await Promise.all([
    host.secureStorage.get(STORAGE_KEYS.accessToken),
    host.secureStorage.get(STORAGE_KEYS.refreshToken),
    host.secureStorage.get(STORAGE_KEYS.accessExpiresAt),
  ]);
  if (refreshToken === null || refreshToken === '') throw authRequired('Signed out: sign in again');
  let access = token !== null && token !== '' && !expired(expiresAt) ? token : await refresh(token);

  const first = await send(url, init, access);
  if (first.status !== 401) return first;

  access = await refresh(access);
  const second = await send(url, init, access); // the one retry
  if (second.status === 401) throw authRequired('The store did not accept the refreshed sign-in: sign in again');
  return second;
}
