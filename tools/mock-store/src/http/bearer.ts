import type { IncomingMessage } from 'node:http';
import { HttpError } from './errors.ts';
import { sessionOf } from '../oauth/tokens.ts';
import type { Session } from '../oauth/tokens.ts';
import type { Account, Store } from '../state/store.ts';

export const REALM = 'golpo-mock-store';
/** RFC 6750 section 2.1: b64token. */
const BEARER = /^bearer +([A-Za-z0-9\-._~+/]+=*)$/i;

function unauthorized(withError: boolean): HttpError {
  const challenge = `Bearer realm="${REALM}"${withError ? ', error="invalid_token"' : ''}`;
  // The body is the same in every case so nothing says why a token was refused.
  return new HttpError(401, 'invalid_token', 'a valid access token is required', { 'www-authenticate': challenge });
}

export interface Authenticated {
  account: Account;
  session: Session;
}

/**
 * Bearer authentication for protected endpoints (account, library, purchases, licence). Call it first in the
 * handler: `const { account } = requireAccount(store, req)`. It throws the 401 itself.
 *
 * Reads exactly one `Authorization: Bearer <token>` header (scheme case-insensitive); never a query string or
 * body. No header: `WWW-Authenticate: Bearer realm="golpo-mock-store"` (RFC 6750 3.1: no error attribute when
 * the request lacked credentials). Anything else wrong (second header, other scheme, malformed, unknown,
 * expired or revoked token, signed-out family): the same plus `error="invalid_token"`. The JSON body is
 * `{"error":"invalid_token","message":...}` in every case.
 */
export function requireAccount(store: Pick<Store, 'state' | 'clock'>, req: IncomingMessage): Authenticated {
  // Node keeps only the first of duplicate Authorization headers, so count them in the raw header list.
  let count = 0;
  for (let i = 0; i < req.rawHeaders.length; i += 2) if (req.rawHeaders[i]?.toLowerCase() === 'authorization') count++;
  if (count === 0) throw unauthorized(false);
  const token = count === 1 ? BEARER.exec(req.headers.authorization ?? '')?.[1] : undefined;
  if (token === undefined) throw unauthorized(true);
  const session = sessionOf(store.state, token, store.clock());
  const account = session && store.state.accounts.find((a) => a.id === session.accountId);
  if (!session || !account) throw unauthorized(true);
  return { account, session };
}
