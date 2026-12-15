// signOut of the mock store plugin: revoke the refresh token at the store, then remove every stored token, and
// complete. The user must never stay locally signed in because the network is down or the store misbehaves, so the
// local wipe happens whatever the revoke does and signOut then resolves (spec: "resolving even if the store cannot be
// reached"). The revoke is best effort:
//   - 200: revoked (RFC 7009: the store also answers 200 when nothing was revoked).
//   - 400 or 401 (already revoked, unknown token): not an error for the user.
//   - 429, 5xx, a transport failure (offline, timeout): not reachable. RESIDUAL RISK: the refresh token then stays
//     valid at the store until it expires; this plugin no longer holds it, so only a copy taken earlier could use it.
// Signed out already (no refresh token): resolves with no request.
//
// The host wipes this plugin's secure storage after signOut returns, fails or times out, and clears nothing else of
// ours; the wipe here is the plugin's own contract (getAccount must report signed out from storage alone) and the
// host's is the safety net. `host.storage` holds no account data in this plugin, so there is nothing else to clear.
//
// A refresh in flight must not write its rotated pair back after the wipe: `endSession` first (stale refreshes
// persist nothing), then the revoke, then `wipe` (the token manager's own), then wait for the in-flight refresh to
// settle and wipe once more in case it wrote before it noticed.
// No token appears in a log entry or an error message: nothing here logs, and nothing is thrown.
import { CLIENT_ID, STORAGE_KEYS, STORE_ORIGIN } from './keys.js';
import { endSession, settleRefresh, wipe } from './tokens.js';

export async function signOut(): Promise<void> {
  const refresh = await host.secureStorage.get(STORAGE_KEYS.refreshToken);
  if (refresh === null || refresh === '') return; // already signed out: no request
  endSession();
  try {
    await host.fetch(STORE_ORIGIN + '/oauth/revoke', {
      method: 'POST',
      headers: { 'content-type': 'application/x-www-form-urlencoded' },
      body: 'token=' + encodeURIComponent(refresh) + '&client_id=' + encodeURIComponent(CLIENT_ID),
    });
  } catch {
    // Unreachable store: see the residual risk above. The wipe below still runs.
  }
  await wipe();
  await settleRefresh();
  await wipe();
}
