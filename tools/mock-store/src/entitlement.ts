import { HttpError } from './http/errors.ts';
import type { Account, MockState, Purchase } from './state/store.ts';

/**
 * Entitlement: an account owns a title when a purchase of that title exists for that account. This is the one
 * place that rule lives; the library, the account summary and (later tasks) the licence and download endpoints
 * all go through it, so no handler filters `state.purchases` by hand and none can forget the account.
 */

/** The account's purchases in purchase order (oldest first). Only ever this account's records. */
export function ownedPurchases(state: MockState, accountId: string): Purchase[] {
  return state.purchases.filter((p) => p.accountId === accountId);
}

/** The purchase that entitles `accountId` to `titleId`, or undefined. Never looks at other accounts. */
export function findEntitlement(state: MockState, accountId: string, titleId: string): Purchase | undefined {
  return state.purchases.find((p) => p.accountId === accountId && p.titleId === titleId);
}

/**
 * Throws unless `account` owns `titleId`, otherwise returns the entitling purchase (its id is the per-purchase key
 * input for the licence task). Unknown catalogue id: 404 `title-not-found` (the catalogue is public, so this tells
 * nothing about anyone's library). Known title not owned: 403 `not-entitled`, the same answer whether nobody or
 * another account owns it, so one account cannot learn what another owns. Call it after `requireAccount`.
 */
export function requireEntitlement(state: MockState, account: Pick<Account, 'id'>, titleId: string): Purchase {
  if (!state.titles.some((t) => t.id === titleId)) throw new HttpError(404, 'title-not-found', 'no such title');
  const purchase = findEntitlement(state, account.id, titleId);
  if (!purchase) throw new HttpError(403, 'not-entitled', 'the account does not own this title');
  return purchase;
}

/**
 * The purchase with this id, whoever owns it, or undefined. Only for the signed download route, where the verified
 * URL signature (not a bearer token) already binds the request to this purchase.
 */
export function purchaseById(state: MockState, purchaseId: string): Purchase | undefined {
  return state.purchases.find((p) => p.id === purchaseId);
}
