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
  /** Set to true by the token endpoint when the code is exchanged. */
  used: boolean;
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
  authorizationCodes: AuthorizationCode[];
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
    authorizationCodes: [],
    settings: { accessTokenTtlSeconds: 15 * 60, downloadUrlTtlSeconds: 10 * 60 },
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
