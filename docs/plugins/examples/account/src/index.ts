// The worked example of the account guide: sign in to a sample shop, read the credits and spend one credit.
// Tokens live only in secure storage. Every request after sign-in goes through `authorisedFetch`, which refreshes the
// access token when it is old, and sends a request again once at most.
import { definePlugin } from '@golpoaudio/plugin-sdk';
import type { AccountSummary, AcquireResult } from '@golpoaudio/plugin-sdk';

const ORIGIN = 'https://shop.example.org';
const CLIENT_ID = 'org.example.account';
const KEYS = { access: 'access_token', refresh: 'refresh_token', expiresAt: 'access_expires_at' } as const;
// Refresh when the access token has less than this left, so a request never starts on a dying token.
const SKEW_MS = 30_000;
// The store's idempotency key format. The host's confirmation token is 22 base64url characters.
const KEY_FORMAT = /^[A-Za-z0-9._~-]{16,128}$/;

type FetchInit = NonNullable<Parameters<typeof host.fetch>[1]>;
type FetchResult = Awaited<ReturnType<typeof host.fetch>>;
interface TokenAnswer {
  access_token?: unknown;
  refresh_token?: unknown;
  expires_in?: unknown;
}

// The sandbox has no btoa, URL or URLSearchParams, so these helpers do the small jobs by hand.
const base64url = (b64: string): string => b64.replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
const form = (params: Record<string, string>): string =>
  Object.keys(params)
    .map((k) => `${encodeURIComponent(k)}=${encodeURIComponent(params[k] as string)}`)
    .join('&');

function queryParam(url: string, name: string): string | null {
  const q = url.indexOf('?');
  if (q < 0) return null;
  for (const pair of url.slice(q + 1).split('#')[0]?.split('&') ?? []) {
    const eq = pair.indexOf('=');
    if (eq > 0 && pair.slice(0, eq) === name) return decodeURIComponent(pair.slice(eq + 1));
  }
  return null;
}

// A failure is one of the five error codes. The detail goes in the message, and never a token.
const authRequired = (detail: string): Error => new host.PluginError('auth-required', detail);

function throwOnFault(answer: FetchResult, what: string): void {
  if (answer.status === 429) {
    const after = Number(answer.headers['retry-after']);
    throw new host.PluginError('rate-limited', `The shop is rate limiting ${what}`, { retryAfterSeconds: Number.isFinite(after) && after >= 0 ? Math.ceil(after) : undefined });
  }
  if (answer.status >= 500) throw new host.PluginError('network', `The shop failed to answer ${what} (status ${answer.status})`);
}

async function wipe(): Promise<void> {
  for (const key of Object.values(KEYS)) await host.secureStorage.remove(key);
}

async function store(access: string, refresh: string, expiresIn: unknown): Promise<void> {
  const lifetime = typeof expiresIn === 'number' && expiresIn > 0 ? expiresIn : 900;
  // The refresh token goes first. A store that rotates it has spent the old one, so it must never be lost.
  await host.secureStorage.set(KEYS.refresh, refresh);
  await host.secureStorage.set(KEYS.access, access);
  await host.secureStorage.set(KEYS.expiresAt, String(Date.now() + lifetime * 1000));
}

async function runSignIn(): Promise<void> {
  const state = base64url(await host.crypto.randomBytes(16));
  const verifier = base64url(await host.crypto.randomBytes(32));
  const challenge = base64url(await host.crypto.sha256(verifier));
  const redirectUri = host.auth.callbackUrl;
  const query = form({ response_type: 'code', client_id: CLIENT_ID, redirect_uri: redirectUri, state, code_challenge: challenge, code_challenge_method: 'S256' });

  // The host shows the sheet. The plugin never sees the password. The call rejects with `cancelled` when the user closes it.
  const sheet = await host.auth.openSignIn({ url: `${ORIGIN}/oauth/authorize?${query}` });

  if (queryParam(sheet.callbackUrl, 'state') !== state) throw authRequired('Sign-in failed: the answer did not match this sign-in');
  const denied = queryParam(sheet.callbackUrl, 'error');
  if (denied === 'access_denied') throw new host.PluginError('auth-required', 'Sign-in was cancelled', { reason: 'cancelled' });
  const code = queryParam(sheet.callbackUrl, 'code');
  if (denied !== null || code === null || code === '') throw authRequired('Sign-in failed: the shop sent no code');

  const answer = await host.fetch(`${ORIGIN}/oauth/token`, {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: form({ grant_type: 'authorization_code', code, code_verifier: verifier, redirect_uri: redirectUri, client_id: CLIENT_ID }),
    responseType: 'json',
  });
  const body = answer.body as TokenAnswer | null;
  if (answer.status !== 200 || typeof body?.access_token !== 'string' || typeof body.refresh_token !== 'string') {
    throw authRequired(`Sign-in failed: the shop rejected the code (status ${answer.status})`);
  }
  await store(body.access_token, body.refresh_token, body.expires_in);
}

// One refresh at a time: callers that need one while it runs share its promise.
let inflight: Promise<string> | null = null;

async function refreshOnce(stale: string | null): Promise<string> {
  const refresh = await host.secureStorage.get(KEYS.refresh);
  if (refresh === null || refresh === '') throw authRequired('Signed out: sign in again');
  // A call that ran just before this one may have refreshed already. Use its token and send nothing.
  const current = await host.secureStorage.get(KEYS.access);
  if (current !== null && current !== stale && !isExpired(await host.secureStorage.get(KEYS.expiresAt))) return current;

  // A failure of the transport rejects here as the host made it. The tokens stay as they are.
  const answer = await host.fetch(`${ORIGIN}/oauth/token`, {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: form({ grant_type: 'refresh_token', refresh_token: refresh, client_id: CLIENT_ID }),
    responseType: 'json',
  });
  if (answer.status === 400 || answer.status === 401) {
    await wipe();
    throw authRequired('The shop no longer accepts this sign-in: sign in again');
  }
  throwOnFault(answer, 'the token refresh');
  const body = answer.body as TokenAnswer | null;
  if (answer.status !== 200 || typeof body?.access_token !== 'string' || typeof body.refresh_token !== 'string') {
    await wipe();
    throw authRequired(`The shop sent no usable tokens (status ${answer.status}): sign in again`);
  }
  await store(body.access_token, body.refresh_token, body.expires_in);
  return body.access_token;
}

function refresh(stale: string | null): Promise<string> {
  if (inflight !== null) return inflight;
  const run = refreshOnce(stale).finally(() => {
    inflight = null;
  });
  inflight = run;
  return run;
}

function isExpired(expiresAt: string | null): boolean {
  return expiresAt === null || !/^[0-9]{1,16}$/.test(expiresAt) || Number(expiresAt) - SKEW_MS <= Date.now();
}

const send = (url: string, init: FetchInit, access: string): Promise<FetchResult> =>
  host.fetch(url, { ...init, headers: { ...(init.headers ?? {}), authorization: `Bearer ${access}` } });

// Every authenticated request goes through here. It sends the same request again once, after a refresh, when the shop answers 401.
async function authorisedFetch(url: string, init: FetchInit = {}): Promise<FetchResult> {
  const [token, refreshToken, expiresAt] = await Promise.all([host.secureStorage.get(KEYS.access), host.secureStorage.get(KEYS.refresh), host.secureStorage.get(KEYS.expiresAt)]);
  if (refreshToken === null || refreshToken === '') throw authRequired('Signed out: sign in again');
  let access = token !== null && token !== '' && !isExpired(expiresAt) ? token : await refresh(token);

  const first = await send(url, init, access);
  if (first.status !== 401) return first;
  access = await refresh(access);
  const second = await send(url, init, access);
  if (second.status === 401) throw authRequired('The shop did not accept the refreshed sign-in: sign in again');
  return second;
}

const isCount = (v: unknown): v is number => typeof v === 'number' && Number.isInteger(v) && v >= 0;

export default definePlugin(
  {
    apiVersion: '1.0',
    capabilities: ['account'],
    permissions: { network: ['shop.example.org'], signIn: ['shop.example.org'], secureStorage: true },
  },
  {
    async signIn(): Promise<void> {
      await runSignIn();
    },

    // The host wipes secure storage after this call. Removing the keys here as well keeps the plugin correct without it.
    async signOut(): Promise<void> {
      await wipe();
    },

    async getAccount(): Promise<AccountSummary> {
      const refreshToken = await host.secureStorage.get(KEYS.refresh);
      if (refreshToken === null || refreshToken === '') return { signedIn: false };

      const answer = await authorisedFetch(`${ORIGIN}/v1/account`, { responseType: 'json' });
      throwOnFault(answer, 'the account request');
      const body = answer.body as { name?: unknown; credits?: unknown; owned?: unknown } | null;
      if (answer.status !== 200 || body === null || !isCount(body.credits)) {
        throw new host.PluginError('network', `The shop sent an unusable answer to the account request (status ${answer.status})`);
      }
      const summary: AccountSummary = { signedIn: true, creditBalance: body.credits };
      if (typeof body.name === 'string') summary.displayName = body.name;
      if (isCount(body.owned)) summary.ownedCount = body.owned;
      return summary;
    },

    async acquire(id, method, options): Promise<AcquireResult> {
      const token: unknown = options?.confirmationToken;
      // No usable confirmation, no charge, and no request.
      if (method !== 'credit' || typeof token !== 'string' || !KEY_FORMAT.test(token)) {
        throw new host.PluginError('not-entitled', 'No usable spend confirmation was given: nothing was charged');
      }
      const refreshToken = await host.secureStorage.get(KEYS.refresh);
      if (refreshToken === null || refreshToken === '') throw authRequired('Signed out: sign in again');

      // One purchase request per call. The token is the idempotency key, so a repeat of this call never charges twice.
      const answer = await authorisedFetch(`${ORIGIN}/v1/purchases`, {
        method: 'POST',
        headers: { 'content-type': 'application/json', 'idempotency-key': token },
        body: JSON.stringify({ titleId: id, method: 'credit' }),
        responseType: 'json',
      });
      const error = (answer.body as { error?: unknown } | null)?.error;
      if (answer.status === 200 || answer.status === 201 || (answer.status === 409 && error === 'already-owned')) return { status: 'owned' };
      if (answer.status === 202) return { status: 'pending' };
      if (answer.status === 402) throw new host.PluginError('not-entitled', 'The account does not have enough credits: nothing was charged');
      if (answer.status === 404) throw new host.PluginError('not-entitled', 'The shop has no such title for sale', { reason: 'not-found' });
      // After a 5xx the outcome is unknown. Do not send the request again: the user's retry carries a new confirmation.
      throwOnFault(answer, 'the purchase request');
      throw new host.PluginError('network', `The shop sent an unusable answer to the purchase request (status ${answer.status})`);
    },
  },
);
