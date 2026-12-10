import { createHash } from 'node:crypto';
import { MAX_TOKEN_LENGTH } from '../catalogue/search.ts';
import { ownedPurchases, requireEntitlement } from '../entitlement.ts';
import { requireAccount } from '../http/bearer.ts';
import { HttpError } from '../http/errors.ts';
import { sendJson } from '../http/json.ts';
import type { RouteModule } from '../service.ts';
import type { MockState, Purchase } from '../state/store.ts';
import { limitOf, queryParams } from './catalogue.ts';
import { view as purchaseView } from './purchases.ts';

const PRIVATE = { 'cache-control': 'no-store, private' };

/** Library item: the title's listing fields plus how and when it was acquired. */
function libraryItem(state: MockState, p: Purchase) {
  const title = state.titles.find((t) => t.id === p.titleId);
  return {
    purchaseId: p.id,
    titleId: p.titleId,
    title: title?.title ?? p.titleId,
    authors: title?.authors ?? [],
    coverPath: `/v1/titles/${p.titleId}/cover`,
    samplePath: `/v1/titles/${p.titleId}/sample`,
    method: p.method,
    marketplace: p.marketplace,
    purchasedAt: new Date(p.purchasedAt).toISOString(),
  };
}

/** The token is bound to the account: its fingerprint hashes the account id, so another account's token is refused. */
const fingerprint = (accountId: string): string => createHash('sha256').update(`library\n${accountId}`).digest('hex').slice(0, 16);

const encodeToken = (accountId: string, offset: number): string =>
  Buffer.from(JSON.stringify({ v: 1, o: offset, f: fingerprint(accountId) }), 'utf8').toString('base64url');

function decodeToken(token: string, accountId: string, total: number): number {
  const bad = (): HttpError => new HttpError(400, 'invalid-page-token', 'the page token is not valid for this library');
  if (token.length === 0 || token.length > MAX_TOKEN_LENGTH || !/^[A-Za-z0-9_-]+$/.test(token)) throw bad();
  let value: unknown;
  try {
    value = JSON.parse(Buffer.from(token, 'base64url').toString('utf8'));
  } catch {
    throw bad();
  }
  if (typeof value !== 'object' || value === null) throw bad();
  const { v, o, f } = value as Record<string, unknown>;
  if (v !== 1 || typeof o !== 'number' || !Number.isInteger(o) || o < 1 || o >= total) throw bad();
  if (f !== fingerprint(accountId)) throw bad();
  return o;
}

/**
 * Signed-in views of what an account owns. Every handler calls `requireAccount` first and reads only that
 * account's purchases (through `src/entitlement.ts`), so no code path names another account.
 *
 * - `GET /v1/library?limit=&pageToken=`: `{ total, items, nextPage? }`, oldest purchase first (stable under new
 *   purchases, which append), limit 1 to 50 (default 20), opaque account-bound page token.
 * - `GET /v1/library/:id`: the item when owned; 404 `title-not-found` (unknown id) or 403 `not-entitled`.
 * - `GET /v1/purchases/:id`: the caller's own purchase; 404 `purchase-not-found` for another account's id and for
 *   an unknown id alike.
 */
export const libraryRoutes: RouteModule = ({ store }) => [
  {
    method: 'GET',
    path: '/v1/library',
    handler: ({ req, res, url }) => {
      const { account } = requireAccount(store, req);
      const params = queryParams(url, ['limit', 'pageToken']);
      const limit = limitOf(params);
      const state = store.state;
      const mine = ownedPurchases(state, account.id);
      const token = params.get('pageToken');
      const offset = token === undefined ? 0 : decodeToken(token, account.id, mine.length);
      const items = mine.slice(offset, offset + limit);
      const next = offset + items.length;
      sendJson(
        res,
        200,
        {
          total: mine.length,
          items: items.map((p) => libraryItem(state, p)),
          ...(next < mine.length ? { nextPage: encodeToken(account.id, next) } : {}),
        },
        PRIVATE,
      );
    },
  },
  {
    method: 'GET',
    path: '/v1/library/:id',
    handler: ({ req, res, url, params }) => {
      const { account } = requireAccount(store, req);
      queryParams(url, []);
      const purchase = requireEntitlement(store.state, account, params['id'] ?? '');
      sendJson(res, 200, libraryItem(store.state, purchase), PRIVATE);
    },
  },
  {
    method: 'GET',
    path: '/v1/purchases/:id',
    handler: ({ req, res, url, params }) => {
      const { account } = requireAccount(store, req);
      queryParams(url, []);
      const purchase = ownedPurchases(store.state, account.id).find((p) => p.id === params['id']);
      if (!purchase) throw new HttpError(404, 'purchase-not-found', 'no such purchase');
      sendJson(res, 200, purchaseView(purchase), PRIVATE);
    },
  },
];
