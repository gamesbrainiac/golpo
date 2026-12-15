// Sign-in of the mock store plugin: the authorization code flow with PKCE (RFC 7636) through host.auth.openSignIn.
// The plugin never sees the username or password; tokens go only to host.secureStorage and never to a log.
// Error policy (owner decision of 2026-12-15): a plugin sets only reason `cancelled` on auth-required, so a failed
// exchange is an auth-required error with the detail in its message; no message holds the code, verifier, state
// or a token. Exception (status.ts): a 429 of the exchange is rate-limited with the Retry-After hint and a 5xx is
// network, because the store refused nothing; every other failed exchange is auth-required.
import { CLIENT_ID, STORAGE_KEYS, STORE_ORIGIN } from './keys.js';
import { throwOnFault } from './status.js';

/** Standard base64 (what host.crypto returns) to base64url without padding. The sandbox has no btoa or atob. */
export function base64url(b64: string): string {
  return b64.replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

function query(params: Record<string, string>): string {
  return Object.keys(params)
    .map((k) => encodeURIComponent(k) + '=' + encodeURIComponent(params[k] as string))
    .join('&');
}

/** One query parameter of a URL, or null. The sandbox has no URL or URLSearchParams. */
export function queryParam(url: string, name: string): string | null {
  const q = url.indexOf('?');
  if (q < 0) return null;
  const end = url.indexOf('#', q);
  const pairs = url.slice(q + 1, end < 0 ? url.length : end).split('&');
  for (const pair of pairs) {
    const eq = pair.indexOf('=');
    let key: string;
    try {
      key = decodeURIComponent((eq < 0 ? pair : pair.slice(0, eq)).replace(/\+/g, ' '));
    } catch {
      continue;
    }
    if (key !== name) continue;
    if (eq < 0) return '';
    try {
      return decodeURIComponent(pair.slice(eq + 1).replace(/\+/g, ' '));
    } catch {
      return null;
    }
  }
  return null;
}

function interrupted(detail: string): Error {
  return new host.PluginError('auth-required', 'Sign-in failed: ' + detail);
}

/** The OAuth error code of a failed token answer, only if it is a short plain token (never echoes other text). */
function oauthError(body: unknown): string {
  const e = typeof body === 'object' && body !== null ? (body as { error?: unknown }).error : undefined;
  return typeof e === 'string' && /^[A-Za-z0-9_.-]{1,40}$/.test(e) ? e : 'unknown error';
}

/** Runs the whole sign-in; resolves when the tokens are in secure storage. */
export async function runSignIn(): Promise<void> {
  const state = base64url(await host.crypto.randomBytes(16));
  // 32 random bytes give a 43-character verifier, as RFC 7636 asks.
  const verifier = base64url(await host.crypto.randomBytes(32));
  const challenge = base64url(await host.crypto.sha256(verifier));
  const redirectUri = host.auth.callbackUrl;

  const sheet = await host.auth.openSignIn({
    url:
      STORE_ORIGIN +
      '/oauth/authorize?' +
      query({
        response_type: 'code',
        client_id: CLIENT_ID,
        redirect_uri: redirectUri,
        state,
        code_challenge: challenge,
        code_challenge_method: 'S256',
      }),
  });

  // A mismatch is a failure, not a retry: another app may have been offered the redirect.
  if (queryParam(sheet.callbackUrl, 'state') !== state) throw interrupted('the answer did not match this sign-in');
  const denied = queryParam(sheet.callbackUrl, 'error');
  if (denied === 'access_denied') throw new host.PluginError('auth-required', 'Sign-in was cancelled', { reason: 'cancelled' });
  if (denied !== null) throw interrupted('the store refused the sign-in (' + oauthError({ error: denied }) + ')');
  const code = queryParam(sheet.callbackUrl, 'code');
  if (code === null || code === '') throw interrupted('the store sent no code');

  const answer = await host.fetch(STORE_ORIGIN + '/oauth/token', {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: query({
      grant_type: 'authorization_code',
      code,
      code_verifier: verifier,
      redirect_uri: redirectUri,
      client_id: CLIENT_ID,
    }),
    responseType: 'json',
  });
  throwOnFault(answer, 'the code exchange'); // 429 is rate-limited, 5xx is network: not a refusal of this sign-in
  const body = answer.body as { access_token?: unknown; refresh_token?: unknown; expires_in?: unknown } | null;
  if (answer.status !== 200 || body === null || typeof body !== 'object') {
    throw interrupted('the store rejected the code exchange (' + oauthError(body) + ', status ' + answer.status + ')');
  }
  const { access_token: access, refresh_token: refresh, expires_in: expiresIn } = body;
  if (typeof access !== 'string' || access === '' || typeof refresh !== 'string' || refresh === '') {
    throw interrupted('the store answered without tokens');
  }
  const lifetime = typeof expiresIn === 'number' && expiresIn > 0 ? expiresIn : 900;

  // Refresh token first: it is the long-lived one. A failed write leaves nothing behind.
  try {
    await host.secureStorage.set(STORAGE_KEYS.refreshToken, refresh);
    await host.secureStorage.set(STORAGE_KEYS.accessToken, access);
    await host.secureStorage.set(STORAGE_KEYS.accessExpiresAt, String(Date.now() + lifetime * 1000));
  } catch (error) {
    for (const key of Object.values(STORAGE_KEYS)) {
      try {
        await host.secureStorage.remove(key);
      } catch {
        // best effort
      }
    }
    throw error;
  }
}
