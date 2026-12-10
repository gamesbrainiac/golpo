import { requireAccount } from '../http/bearer.ts';
import { ownedPurchases } from '../entitlement.ts';
import { sendJson } from '../http/json.ts';
import type { RouteModule } from '../service.ts';

/**
 * `GET /v1/account`: display name, credit balance and owned count (spec "Library and account"). The first
 * protected endpoint, so the sign-in and token scenarios can prove a token works or is revoked. The owned
 * count is the number of purchases of the signed-in account, read live from the state.
 */
export const accountRoutes: RouteModule = ({ store }) => [
  {
    method: 'GET',
    path: '/v1/account',
    handler: ({ req, res }) => {
      const { account } = requireAccount(store, req);
      sendJson(res, 200, { displayName: account.displayName, credits: account.credits, ownedCount: ownedPurchases(store.state, account.id).length });
    },
  },
];
