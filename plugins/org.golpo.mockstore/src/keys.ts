// The mock store plugin's constants shared by its modules. The secure-storage key names are the contract between
// sign-in (REF-504, writes them), the token manager (REF-505, rotates them) and getAccount and signOut (REF-506,
// REF-511). Keys may hold only A-Z a-z 0-9 _ - (host API 3.7). Values are strings.

/** The store's host, the one in permissions.network and permissions.signIn. */
export const STORE_ORIGIN = 'https://mock-store.golpo.test';

/** The OAuth client id of this plugin (the store's registered public client). */
export const CLIENT_ID = 'org.golpo.mockstore';

/** Secure-storage keys. */
export const STORAGE_KEYS = {
  /** The bearer access token. */
  accessToken: 'access_token',
  /** The refresh token (rotates on every refresh). */
  refreshToken: 'refresh_token',
  /** When the access token expires: epoch milliseconds as a decimal string (Date.now() + expires_in * 1000). */
  accessExpiresAt: 'access_expires_at',
} as const;
