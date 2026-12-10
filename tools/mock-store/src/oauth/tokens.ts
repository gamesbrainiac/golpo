import { createHash, randomBytes, randomUUID } from 'node:crypto';
import { activeFault } from '../faults.ts';
import type { AccessTokenRecord, MockState, RefreshTokenRecord, TokenFamily } from '../state/store.ts';

/** 256 random bits each, base64url (43 characters). */
const TOKEN_BYTES = 32;

export interface IssuedTokens {
  accessToken: string;
  refreshToken: string;
  /** Seconds until the access token expires. */
  expiresIn: number;
  familyId: string;
}

/** What the store remembers about a token is its SHA-256, so a dump of the state holds no usable token. */
export function hashToken(token: string): string {
  return createHash('sha256').update(token).digest('hex');
}

const newToken = (): string => randomBytes(TOKEN_BYTES).toString('base64url');

/**
 * Access-token lifetime in seconds for tokens issued to `accountId`. The one place the lifetime is decided: an
 * active `expired-token` fault (the account's or a global one) makes it 0, so tokens issued while it is on
 * are expired the moment they are issued (`expires_in: 0`). The fault also rejects tokens issued earlier (see
 * `requireAccount`).
 */
export function accessTtlSeconds(state: MockState, accountId: string): number {
  return activeFault(state, 'expired-token', accountId) ? 0 : state.settings.accessTokenTtlSeconds;
}

/** Drops everything that can no longer matter: expired access tokens and whole expired families. */
export function pruneTokens(state: MockState, now: number): void {
  state.tokenFamilies = state.tokenFamilies.filter((f) => f.expiresAt > now);
  const live = new Set(state.tokenFamilies.map((f) => f.id));
  state.accessTokens = state.accessTokens.filter((t) => t.expiresAt > now && live.has(t.familyId));
  // Rotated refresh tokens stay until their family ends: that is what makes reuse detectable.
  state.refreshTokens = state.refreshTokens.filter((t) => live.has(t.familyId));
}

function mint(state: MockState, family: TokenFamily, now: number): IssuedTokens {
  const { settings } = state;
  const accessToken = newToken();
  const refreshToken = newToken();
  const ttl = accessTtlSeconds(state, family.accountId);
  const access: AccessTokenRecord = {
    hash: hashToken(accessToken),
    familyId: family.id,
    accountId: family.accountId,
    clientId: family.clientId,
    issuedAt: now,
    expiresAt: now + ttl * 1000,
    revoked: false,
  };
  const refresh: RefreshTokenRecord = {
    hash: hashToken(refreshToken),
    familyId: family.id,
    accountId: family.accountId,
    clientId: family.clientId,
    issuedAt: now,
    expiresAt: Math.min(now + settings.refreshTokenTtlSeconds * 1000, family.expiresAt),
    rotated: false,
  };
  state.accessTokens.push(access);
  state.refreshTokens.push(refresh);
  return { accessToken, refreshToken, expiresIn: Math.max(0, ttl), familyId: family.id };
}

/** Starts a new sign-in (family) with its first token pair. */
export function issueFamily(state: MockState, accountId: string, clientId: string, now: number): IssuedTokens {
  pruneTokens(state, now);
  const family: TokenFamily = {
    id: randomUUID(),
    accountId,
    clientId,
    createdAt: now,
    expiresAt: now + state.settings.refreshFamilyMaxSeconds * 1000,
    revoked: false,
  };
  state.tokenFamilies.push(family);
  return mint(state, family, now);
}

export function revokeFamily(state: MockState, familyId: string): void {
  const family = state.tokenFamilies.find((f) => f.id === familyId);
  if (family) family.revoked = true;
}

export type RefreshResult =
  | { ok: true; tokens: IssuedTokens }
  | { ok: false; reason: 'unknown' | 'wrong-client' | 'reuse' | 'expired' };

/**
 * Rotation. A live refresh token is marked rotated and answered with a new pair. A token that was already
 * rotated, or whose family was revoked, is reuse: the family is revoked (so the legitimate holder is signed
 * out too) and the caller answers `invalid_grant`. A token of another client changes nothing.
 */
export function rotate(state: MockState, presented: string, clientId: string, now: number): RefreshResult {
  pruneTokens(state, now);
  const hash = hashToken(presented);
  const record = state.refreshTokens.find((t) => t.hash === hash);
  if (!record) return { ok: false, reason: 'unknown' };
  if (record.clientId !== clientId) return { ok: false, reason: 'wrong-client' };
  const family = state.tokenFamilies.find((f) => f.id === record.familyId);
  if (!family) return { ok: false, reason: 'unknown' };
  if (record.rotated || family.revoked) {
    family.revoked = true;
    return { ok: false, reason: 'reuse' };
  }
  if (record.expiresAt <= now || !state.accounts.some((a) => a.id === record.accountId)) return { ok: false, reason: 'expired' };
  record.rotated = true;
  return { ok: true, tokens: mint(state, family, now) };
}

/**
 * RFC 7009. Revoking a refresh token revokes its whole family; revoking an access token revokes that token
 * only. `clientId` (when the caller gave one) must own the token, otherwise nothing happens. Returns nothing:
 * the endpoint answers 200 whether or not anything was revoked.
 */
export function revoke(state: MockState, token: string, clientId: string | null, now: number): void {
  pruneTokens(state, now);
  const hash = hashToken(token);
  const refresh = state.refreshTokens.find((t) => t.hash === hash);
  if (refresh) {
    if (clientId === null || refresh.clientId === clientId) revokeFamily(state, refresh.familyId);
    return;
  }
  const access = state.accessTokens.find((t) => t.hash === hash);
  if (access && (clientId === null || access.clientId === clientId)) access.revoked = true;
}

export interface Session {
  accountId: string;
  clientId: string;
  familyId: string;
  expiresAt: number;
}

/** The live session behind an access token, or null when it is unknown, expired, revoked or its account is gone. */
export function sessionOf(state: MockState, token: string, now: number): Session | null {
  const hash = hashToken(token);
  const record = state.accessTokens.find((t) => t.hash === hash);
  if (!record || record.revoked || record.expiresAt <= now) return null;
  const family = state.tokenFamilies.find((f) => f.id === record.familyId);
  if (!family || family.revoked || family.expiresAt <= now) return null;
  if (!state.accounts.some((a) => a.id === record.accountId)) return null;
  return { accountId: record.accountId, clientId: record.clientId, familyId: record.familyId, expiresAt: record.expiresAt };
}
