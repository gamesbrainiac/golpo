import { createHash } from 'node:crypto';
import type { IncomingMessage, ServerResponse } from 'node:http';
import { safeEqual } from '../http/control.ts';
import { readBody, sendJson } from '../http/json.ts';
import { issueFamily, revoke, revokeFamily, rotate } from '../oauth/tokens.ts';
import type { IssuedTokens } from '../oauth/tokens.ts';
import type { RouteModule } from '../service.ts';

const MAX_FORM_BYTES = 16 * 1024;
/** RFC 7636 section 4.1: 43 to 128 characters of the unreserved set. */
const VERIFIER_PATTERN = /^[A-Za-z0-9\-._~]{43,128}$/;
/** Longest value accepted for any token or code parameter (ours are 43 characters). */
const MAX_VALUE_CHARS = 512;

const HEADERS = { 'cache-control': 'no-store', pragma: 'no-cache' };

/** RFC 6749 section 5.2 error codes this endpoint answers. */
type OAuthError = 'invalid_request' | 'invalid_client' | 'invalid_grant' | 'unsupported_grant_type';

/** Thrown inside the handlers and turned into the 400 JSON answer. Carries no secret, only a fixed text. */
class OAuthFailure extends Error {
  readonly code: OAuthError;
  constructor(code: OAuthError, description: string) {
    super(description);
    this.code = code;
  }
}

/**
 * Reads the form-encoded body. Only `application/x-www-form-urlencoded` is accepted (RFC 6749 3.2). Returns
 * a reader that insists on a parameter appearing exactly once (RFC 6749 3.2: parameters MUST NOT repeat).
 */
async function readForm(req: IncomingMessage): Promise<(name: string, required?: boolean) => string | undefined> {
  const type = (req.headers['content-type'] ?? '').split(';')[0]?.trim().toLowerCase();
  if (type !== 'application/x-www-form-urlencoded') {
    throw new OAuthFailure('invalid_request', 'the body must be application/x-www-form-urlencoded');
  }
  const form = new URLSearchParams((await readBody(req, MAX_FORM_BYTES)).toString('utf8'));
  return (name, required = true) => {
    const all = form.getAll(name);
    if (all.length > 1) throw new OAuthFailure('invalid_request', `${name} must not be repeated`);
    const value = all[0];
    if (value === undefined || value === '') {
      if (required) throw new OAuthFailure('invalid_request', `${name} is required`);
      return undefined;
    }
    if (value.length > MAX_VALUE_CHARS) throw new OAuthFailure('invalid_request', `${name} is too long`);
    return value;
  };
}

function tokenResponse(res: ServerResponse, t: IssuedTokens): void {
  sendJson(
    res,
    200,
    { access_token: t.accessToken, token_type: 'Bearer', expires_in: t.expiresIn, refresh_token: t.refreshToken },
    HEADERS,
  );
}

function failure(res: ServerResponse, e: OAuthFailure): void {
  sendJson(res, 400, { error: e.code, error_description: e.message }, HEADERS);
}

/**
 * `/oauth/token` and `/oauth/revoke`. The client is public (no secret: PKCE is the proof), so `client_id`
 * identifies it and nothing else.
 *
 * Authorization code exchange. Order of checks: content type, `grant_type`, the four parameters present exactly
 * once (`invalid_request`), the client is known (`invalid_client`), the verifier has the RFC 7636 form
 * (`invalid_request`, nothing is burned), then the code: unknown, bound to another client, or bound to another
 * redirect address answers `invalid_grant` and changes nothing; an already used code answers `invalid_grant` and
 * revokes the tokens issued from it (RFC 6749 4.1.2); an expired code answers `invalid_grant`. From here the
 * code is burned (`used = true`) whatever happens next, so a wrong verifier costs the attacker the code.
 * The verifier is compared in constant time against the stored challenge. A used code that was already pruned
 * (codes are pruned when they expire) is simply unknown.
 */
export const tokenRoutes: RouteModule = ({ store }) => {
  const exchangeCode = (param: (n: string, required?: boolean) => string | undefined, res: ServerResponse): void => {
    const code = param('code') as string;
    const redirectUri = param('redirect_uri') as string;
    const clientId = param('client_id') as string;
    const verifier = param('code_verifier') as string;
    const state = store.state;
    if (!state.clients.some((c) => safeEqual(c.clientId, clientId))) throw new OAuthFailure('invalid_client', 'unknown client');
    if (!VERIFIER_PATTERN.test(verifier)) {
      throw new OAuthFailure('invalid_request', 'code_verifier must be 43 to 128 characters of A-Z a-z 0-9 - . _ ~');
    }
    const now = store.clock();
    const record = state.authorizationCodes.find((c) => safeEqual(c.code, code));
    const invalid = new OAuthFailure('invalid_grant', 'the authorization code is invalid, expired or already used');
    if (!record || record.clientId !== clientId) throw invalid;
    if (record.used) {
      if (record.familyId !== undefined) revokeFamily(state, record.familyId);
      throw invalid;
    }
    if (record.expiresAt <= now || record.redirectUri !== redirectUri) throw invalid;
    record.used = true;
    const challenge = createHash('sha256').update(verifier).digest('base64url');
    if (!safeEqual(challenge, record.codeChallenge)) throw invalid;
    if (!state.accounts.some((a) => a.id === record.accountId)) throw invalid;
    const tokens = issueFamily(state, record.accountId, record.clientId, now);
    record.familyId = tokens.familyId;
    tokenResponse(res, tokens);
  };

  const refresh = (param: (n: string, required?: boolean) => string | undefined, res: ServerResponse): void => {
    const presented = param('refresh_token') as string;
    const clientId = param('client_id') as string;
    const state = store.state;
    if (!state.clients.some((c) => safeEqual(c.clientId, clientId))) throw new OAuthFailure('invalid_client', 'unknown client');
    const result = rotate(state, presented, clientId, store.clock());
    if (!result.ok) throw new OAuthFailure('invalid_grant', 'the refresh token is invalid, expired or revoked');
    tokenResponse(res, result.tokens);
  };

  return [
    {
      method: 'POST',
      path: '/oauth/token',
      handler: async ({ req, res }) => {
        try {
          const param = await readForm(req);
          const grant = param('grant_type') as string;
          if (grant === 'authorization_code') exchangeCode(param, res);
          else if (grant === 'refresh_token') refresh(param, res);
          else throw new OAuthFailure('unsupported_grant_type', 'grant_type must be authorization_code or refresh_token');
        } catch (e) {
          if (e instanceof OAuthFailure) return failure(res, e);
          throw e;
        }
      },
    },
    {
      // RFC 7009. Always 200 for a well-formed request, whether or not the token existed: no oracle.
      method: 'POST',
      path: '/oauth/revoke',
      handler: async ({ req, res }) => {
        try {
          const param = await readForm(req);
          const token = param('token') as string;
          const clientId = param('client_id', false);
          param('token_type_hint', false);
          if (clientId !== undefined && !store.state.clients.some((c) => safeEqual(c.clientId, clientId))) {
            throw new OAuthFailure('invalid_client', 'unknown client');
          }
          revoke(store.state, token, clientId ?? null, store.clock());
          res.writeHead(200, { ...HEADERS, 'content-length': 0 });
          res.end();
        } catch (e) {
          if (e instanceof OAuthFailure) return failure(res, e);
          throw e;
        }
      },
    },
  ];
};
