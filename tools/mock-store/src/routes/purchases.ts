import { createHash, randomBytes } from 'node:crypto';
import { activeFault, trigger } from '../faults.ts';
import { requireAccount } from '../http/bearer.ts';
import { HttpError } from '../http/errors.ts';
import { readJsonObject, sendJson } from '../http/json.ts';
import type { RouteModule } from '../service.ts';
import type { Purchase } from '../state/store.ts';
import { DEFAULT_MARKETPLACE } from './catalogue.ts';

/** Largest purchase request body: three short fields. */
export const MAX_PURCHASE_BODY_BYTES = 1024;
export const IDEMPOTENCY_HEADER = 'idempotency-key';
/** Key format: 16 to 128 characters of `A-Za-z0-9._~-` (the host's confirmation token is 22 base64url characters). */
const KEY_FORMAT = /^[A-Za-z0-9._~-]{16,128}$/;
const TITLE_ID_FORMAT = /^[a-z0-9][a-z0-9-]{0,63}$/;
const BODY_FIELDS = ['titleId', 'method', 'marketplace'];
/** Every acquisition costs exactly one credit. There is no price anywhere in the store. */
export const CREDIT_COST = 1;

const sha256 = (text: string): string => createHash('sha256').update(text).digest('hex');

export function view(p: Purchase) {
  return {
    id: p.id,
    titleId: p.titleId,
    method: p.method,
    credits: p.credits,
    marketplace: p.marketplace,
    status: 'owned',
    purchasedAt: new Date(p.purchasedAt).toISOString(),
    balance: p.balanceAfter,
  };
}

/**
 * `POST /v1/purchases`: acquire one title with one credit. Body (JSON, at most 1 KiB, no unknown or repeated
 * fields): `{ titleId, method, marketplace? }`; header `Idempotency-Key` is required. Method `credit` is the only
 * one that exists: anything else is refused before any state is read. The check of the key, ownership and balance
 * and the writes below are one synchronous block (no `await` between them), so concurrent requests cannot
 * charge twice or overdraw.
 */
export const purchaseRoutes: RouteModule = ({ store }) => [
  {
    method: 'POST',
    path: '/v1/purchases',
    handler: async ({ req, res }) => {
      const { account } = requireAccount(store, req);
      const body = await readJsonObject(req, MAX_PURCHASE_BODY_BYTES, { rejectDuplicateKeys: true });
      for (const name of Object.keys(body)) {
        if (!BODY_FIELDS.includes(name)) throw new HttpError(400, 'invalid-request', `unknown field ${JSON.stringify(name)}`);
      }
      const { titleId, method, marketplace: requested } = body;
      if (typeof method !== 'string') throw new HttpError(400, 'invalid-request', 'method is required and must be a string');
      // Money never moves here: any method but `credit` is refused with no state read or written.
      if (method !== 'credit') throw new HttpError(400, 'unsupported-method', 'only the credit method is supported');
      if (typeof titleId !== 'string' || !TITLE_ID_FORMAT.test(titleId)) {
        throw new HttpError(400, 'invalid-request', 'titleId is required: a catalogue id');
      }
      if (requested !== undefined && typeof requested !== 'string') {
        throw new HttpError(400, 'invalid-request', 'marketplace must be a string');
      }
      const key = req.headers[IDEMPOTENCY_HEADER];
      if (key === undefined) throw new HttpError(400, 'idempotency-key-required', 'the Idempotency-Key header is required');
      if (typeof key !== 'string' || !KEY_FORMAT.test(key)) {
        throw new HttpError(400, 'invalid-idempotency-key', 'the Idempotency-Key must be 16 to 128 characters of A-Z a-z 0-9 . _ ~ -');
      }

      // ---- from here to the response there is no await: the check and the write are atomic ----
      const state = store.state;
      const marketplace = requested ?? DEFAULT_MARKETPLACE;
      if (!state.marketplaces.includes(marketplace)) {
        throw new HttpError(400, 'unknown-marketplace', `unknown marketplace; known: ${state.marketplaces.join(', ')}`);
      }
      const keyHash = sha256(key);
      const requestHash = sha256(JSON.stringify([titleId, 'credit', marketplace]));
      const mine = state.purchases.filter((p) => p.accountId === account.id);
      const replay = mine.find((p) => p.keyHash === keyHash);
      if (replay) {
        if (replay.requestHash !== requestHash) {
          throw new HttpError(409, 'idempotency-key-reused', 'this Idempotency-Key was used for a different request');
        }
        sendJson(res, 201, view(replay), { 'idempotent-replayed': 'true' });
        return;
      }
      const title = state.titles.find((t) => t.id === titleId);
      if (!title) throw new HttpError(404, 'title-not-found', 'no such title');
      if (!title.marketplaces.includes(marketplace)) {
        throw new HttpError(404, 'title-not-available', `the title is not on sale in marketplace ${marketplace}`);
      }
      if (!title.creditEligible) throw new HttpError(422, 'not-credit-eligible', 'the title cannot be acquired with a credit');
      if (mine.some((p) => p.titleId === titleId)) throw new HttpError(409, 'already-owned', 'the account already owns this title');
      if (!Number.isInteger(account.credits) || account.credits < CREDIT_COST) {
        throw new HttpError(402, 'insufficient-credits', 'the account does not have enough credits');
      }
      // REF-412 insufficient-credit fault: refused exactly like a real shortage, before anything is written. It is
      // consumed only when it makes the difference (the account could have paid), after every normal check.
      const forced = activeFault(state, 'insufficient-credit', account.id);
      if (forced) {
        trigger(state, forced);
        throw new HttpError(402, 'insufficient-credits', 'the account does not have enough credits');
      }
      account.credits -= CREDIT_COST;
      const purchase: Purchase = {
        id: `pur_${randomBytes(12).toString('hex')}`,
        accountId: account.id,
        titleId,
        method: 'credit',
        credits: CREDIT_COST,
        marketplace,
        balanceAfter: account.credits,
        purchasedAt: store.clock(),
        keyHash,
        requestHash,
      };
      state.purchases.push(purchase);
      sendJson(res, 201, view(purchase));
    },
  },
];
