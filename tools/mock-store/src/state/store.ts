import type { Fault } from '../faults.ts';
import type { CatalogueTitle } from './catalogue-seed.ts';
import type { Seed, SeedClient, SeedUser } from './seed.ts';

/** Time source. Injected so later tasks (token expiry, URL expiry) can be tested without waiting. */
export type Clock = () => number;

export const systemClock: Clock = () => Date.now();

export interface Account {
  id: string;
  username: string;
  displayName: string;
  password: string;
  credits: number;
}

/** Mutable runtime settings that the admin interface may change and reset restores. */
export interface Settings {
  accessTokenTtlSeconds: number;
  /** Idle lifetime of each refresh token (renewed by every rotation), default 30 days. */
  refreshTokenTtlSeconds: number;
  /** Hard cap on a whole sign-in (token family), measured from the sign-in, default 90 days. */
  refreshFamilyMaxSeconds: number;
  downloadUrlTtlSeconds: number;
}

/**
 * An issued authorization code, in the shape the token endpoint (REF-407) needs: it finds the entry by
 * `code`, checks `expiresAt` against the clock, `used` (single use), `clientId` and `redirectUri` (must equal
 * the token request's), verifies the PKCE verifier against `codeChallenge` (`codeChallengeMethod` is always
 * `S256`) and issues tokens for `accountId`.
 */
export interface AuthorizationCode {
  /** 256 random bits, base64url (43 characters). */
  code: string;
  clientId: string;
  redirectUri: string;
  codeChallenge: string;
  codeChallengeMethod: 'S256';
  accountId: string;
  /** Milliseconds on the injectable clock. */
  issuedAt: number;
  expiresAt: number;
  /** Set to true by the token endpoint when the code is consumed (a successful or a wrong-verifier exchange). */
  used: boolean;
  /** Family of the tokens issued from this code; set only by a successful exchange (replay revokes it). */
  familyId?: string;
}

/** One sign-in: every access and refresh token descended from one code. Revoking it revokes them all. */
export interface TokenFamily {
  id: string;
  accountId: string;
  clientId: string;
  createdAt: number;
  /** Absolute end of the sign-in (`createdAt` + refreshFamilyMaxSeconds); the family is pruned after it. */
  expiresAt: number;
  revoked: boolean;
}

/** Tokens are stored as the SHA-256 (hex) of the opaque value, never the value itself. */
export interface AccessTokenRecord {
  hash: string;
  familyId: string;
  accountId: string;
  clientId: string;
  issuedAt: number;
  expiresAt: number;
  /** Revoked on its own through /oauth/revoke (family revocation is `TokenFamily.revoked`). */
  revoked: boolean;
}

export interface RefreshTokenRecord {
  hash: string;
  familyId: string;
  accountId: string;
  clientId: string;
  issuedAt: number;
  expiresAt: number;
  /** True once exchanged for a new pair; presenting it again is reuse. */
  rotated: boolean;
}

/**
 * One credit purchase (an entitlement). Also the idempotency record: the same account sending the same key
 * again gets this record's result back. Records are created only by a successful acquisition, at most one per
 * account and title, so the collection is bounded by the catalogue size times the account count.
 */
export interface Purchase {
  id: string;
  accountId: string;
  titleId: string;
  /** Always `credit`: the store has no money method. */
  method: 'credit';
  /** Credits charged (always 1). */
  credits: number;
  marketplace: string;
  /** Balance right after this purchase; replays return it unchanged. */
  balanceAfter: number;
  /** Milliseconds on the injectable clock. */
  purchasedAt: number;
  /** SHA-256 (hex) of the idempotency key, and of the canonical request (title, method, marketplace). */
  keyHash: string;
  requestHash: string;
}

/**
 * Everything the service remembers. Nothing is persisted. Later tasks add their collections here
 * (tokens, purchases, faults) and `freshState` gives each an empty or seeded start.
 */
export interface MockState {
  marketplaces: string[];
  titles: CatalogueTitle[];
  clients: SeedClient[];
  accounts: Account[];
  purchases: Purchase[];
  authorizationCodes: AuthorizationCode[];
  tokenFamilies: TokenFamily[];
  accessTokens: AccessTokenRecord[];
  refreshTokens: RefreshTokenRecord[];
  /** Faults switched on through the admin interface (REF-412); reset clears them. */
  faults: Fault[];
  settings: Settings;
}

function freshAccount(u: SeedUser): Account {
  return { id: u.id, username: u.username, displayName: u.displayName, password: u.password, credits: u.credits };
}

/** A new state built from the seed. Shares no object with the seed or with any earlier state. */
export function freshState(seed: Seed): MockState {
  return structuredClone({
    marketplaces: [...seed.marketplaces],
    titles: seed.titles.map((t) => structuredClone(t)),
    clients: seed.clients.map((c) => ({ clientId: c.clientId, redirectUris: [...c.redirectUris] })),
    accounts: seed.users.map(freshAccount),
    purchases: [],
    authorizationCodes: [],
    tokenFamilies: [],
    accessTokens: [],
    refreshTokens: [],
    faults: [],
    settings: {
      accessTokenTtlSeconds: 15 * 60,
      refreshTokenTtlSeconds: 30 * 24 * 3600,
      refreshFamilyMaxSeconds: 90 * 24 * 3600, downloadUrlTtlSeconds: 10 * 60,
    },
  });
}

/** Holds the current state. `reset()` swaps in a fresh deep copy of the seed (in microseconds). */
export class Store {
  readonly #seed: Seed;
  #state: MockState;
  readonly clock: Clock;

  constructor(seed: Seed, clock: Clock = systemClock) {
    this.#seed = seed;
    this.clock = clock;
    this.#state = freshState(seed);
  }

  /** Read this on every request: reset replaces the object. */
  get state(): MockState {
    return this.#state;
  }

  reset(): void {
    this.#state = freshState(this.#seed);
  }
}
