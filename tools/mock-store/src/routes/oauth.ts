import { randomBytes } from 'node:crypto';
import type { ServerResponse } from 'node:http';
import { safeEqual } from '../http/control.ts';
import { HttpError } from '../http/errors.ts';
import { readBody } from '../http/json.ts';
import { sendHtml } from '../http/html.ts';
import { FormTokens } from '../oauth/form-token.ts';
import type { BoundParams } from '../oauth/form-token.ts';
import { requestErrorPage, signInPage } from '../oauth/page.ts';
import type { PageContext, SignInView } from '../oauth/page.ts';
import type { RouteModule } from '../service.ts';
import type { SeedClient } from '../state/seed.ts';

/** Authorization codes live this long (mock-store spec: 60 seconds). */
export const CODE_TTL_MS = 60_000;
/** 256 random bits. */
const CODE_BYTES = 32;
const MAX_FORM_BYTES = 16 * 1024;
const MAX_CREDENTIAL_CHARS = 256;
/** RFC 6749 section A.5: `state` is VSCHAR (printable ASCII). Length cap is ours. */
const STATE_PATTERN = /^[\x20-\x7e]{1,512}$/;
/** RFC 7636: S256 challenge is the unpadded base64url of a SHA-256 digest, always 43 characters. */
const CHALLENGE_PATTERN = /^[A-Za-z0-9_-]{43}$/;
const SCHEME_PATTERN = /^[a-z][a-z0-9+.-]*:/;

const BAD_CREDENTIALS = 'The username or password is incorrect.';
/** Compared against when the user is unknown, so unknown user and wrong password cost the same. */
const DECOY_PASSWORD = 'decoy-password-never-valid';

type Outcome =
  | { kind: 'page-error'; message: string }
  | { kind: 'redirect-error'; client: SeedClient; redirectUri: string; state: string | undefined; error: string; description: string }
  | { kind: 'ok'; client: SeedClient; params: BoundParams };

/**
 * Validation order. Nothing is redirected until the client and the redirect address are trusted:
 * 1. `client_id` (exactly once, a known client), 2. `redirect_uri` (exactly once, byte-for-byte equal to a
 * registered address). A failure of either renders an error page and never redirects (no open redirect).
 * Afterwards errors go to the registered address as `error` plus `state` (RFC 6749 4.1.2.1):
 * 3. `response_type=code`, 4. `state` (required, printable ASCII, at most 512), 5. PKCE: `code_challenge`
 * (43 base64url characters) and `code_challenge_method=S256` (`plain` and a missing method are refused).
 * `scope` and unknown parameters are ignored (the store has no scopes).
 */
function validate(query: URLSearchParams, clients: readonly SeedClient[]): Outcome {
  const one = (name: string): string | undefined | null => {
    const all = query.getAll(name);
    return all.length > 1 ? null : all[0];
  };
  const clientId = one('client_id');
  const client = typeof clientId === 'string' ? clients.find((c) => safeEqual(c.clientId, clientId)) : undefined;
  if (!client) return { kind: 'page-error', message: 'Invalid request: the client is not known to this store.' };
  const redirectUri = one('redirect_uri');
  if (typeof redirectUri !== 'string' || !client.redirectUris.some((r) => safeEqual(r, redirectUri))) {
    return { kind: 'page-error', message: 'Invalid request: the redirect address is not registered for this client.' };
  }
  const state = one('state');
  const fail = (error: string, description: string): Outcome => ({
    kind: 'redirect-error',
    client,
    redirectUri,
    state: typeof state === 'string' && STATE_PATTERN.test(state) ? state : undefined,
    error,
    description,
  });
  if (one('response_type') !== 'code') return fail('unsupported_response_type', 'response_type must be code');
  if (typeof state !== 'string' || !STATE_PATTERN.test(state)) return fail('invalid_request', 'state is required (1 to 512 printable ASCII characters)');
  const challenge = one('code_challenge');
  if (typeof challenge !== 'string' || !CHALLENGE_PATTERN.test(challenge)) {
    return fail('invalid_request', 'code_challenge is required and must be 43 base64url characters (S256)');
  }
  if (one('code_challenge_method') !== 'S256') return fail('invalid_request', 'code_challenge_method must be S256');
  return {
    kind: 'ok',
    client,
    params: { clientId: client.clientId, redirectUri, state, codeChallenge: challenge, codeChallengeMethod: 'S256' },
  };
}

const enc = encodeURIComponent;

function callback(redirectUri: string, fields: Record<string, string | undefined>): string {
  const parts = Object.entries(fields)
    .filter((e): e is [string, string] => e[1] !== undefined)
    .map(([k, v]) => `${k}=${enc(v)}`);
  return `${redirectUri}?${parts.join('&')}`;
}

/** Same-origin form action carrying only the validated parameters (unknown ones are dropped). */
function formAction(p: BoundParams): string {
  return (
    '/oauth/authorize?' +
    [
      ['response_type', 'code'],
      ['client_id', p.clientId],
      ['redirect_uri', p.redirectUri],
      ['state', p.state],
      ['code_challenge', p.codeChallenge],
      ['code_challenge_method', p.codeChallengeMethod],
    ]
      .map(([k, v]) => `${k}=${enc(v as string)}`)
      .join('&')
  );
}

/**
 * Content-Security-Policy. No script, image, font or network source at all; the one inline style needs the
 * nonce. `form-action` allows the page's own origin plus the URL schemes of the client's registered callback
 * addresses (scheme sources, not full addresses): Chromium applies `form-action` to the redirect that follows
 * a form POST, so without those schemes the 303 to `golpo-plugin://...` would be blocked, while a scheme-only
 * source is the form that every engine matches reliably for custom schemes. The server still sends the redirect
 * only to an exactly matching registered address, so the CSP is a second layer, not the check.
 */
export function contentSecurityPolicy(nonce: string, redirectUris: readonly string[]): string {
  const schemes = [...new Set(redirectUris.map((u) => SCHEME_PATTERN.exec(u)?.[0]).filter((s): s is string => s !== undefined))];
  return [
    "default-src 'none'",
    `style-src 'nonce-${nonce}'`,
    schemes.length > 0 ? `form-action 'self' ${schemes.join(' ')}` : "form-action 'none'",
    "frame-ancestors 'none'",
    "base-uri 'none'",
  ].join('; ');
}

function pageHeaders(nonce: string, redirectUris: readonly string[]): Record<string, string> {
  return {
    'content-security-policy': contentSecurityPolicy(nonce, redirectUris),
    'x-frame-options': 'DENY',
    'referrer-policy': 'no-referrer',
    'cache-control': 'no-store',
    pragma: 'no-cache',
  };
}

function redirect(res: ServerResponse, location: string): void {
  res.writeHead(303, {
    location,
    'content-length': 0,
    'cache-control': 'no-store',
    'referrer-policy': 'no-referrer',
  });
  res.end();
}

export const oauthRoutes: RouteModule = ({ store }) => {
  const tokens = new FormTokens(randomBytes(32));

  const render = (res: ServerResponse, status: number, client: SeedClient, build: (ctx: PageContext) => string): void => {
    const nonce = randomBytes(16).toString('base64');
    sendHtml(res, status, build({ nonce }), pageHeaders(nonce, client.redirectUris));
  };
  const renderSignIn = (res: ServerResponse, status: number, client: SeedClient, p: BoundParams, extra: Partial<SignInView> = {}): void =>
    render(res, status, client, (ctx) =>
      signInPage(ctx, { action: formAction(p), formToken: tokens.issue(store.clock(), p), ...extra }),
    );
  /** The error page has no form, so its `form-action` is just 'none' (no client is trusted yet). */
  const renderPageError = (res: ServerResponse, message: string): void => {
    const nonce = randomBytes(16).toString('base64');
    sendHtml(res, 400, requestErrorPage({ nonce }, message), pageHeaders(nonce, []));
  };
  const rejected = (res: ServerResponse, o: Exclude<Outcome, { kind: 'ok' }>): void => {
    if (o.kind === 'page-error') renderPageError(res, o.message);
    else redirect(res, callback(o.redirectUri, { error: o.error, error_description: o.description, state: o.state }));
  };

  return [
    {
      method: 'GET',
      path: '/oauth/authorize',
      handler: ({ res, url }) => {
        const outcome = validate(url.searchParams, store.state.clients);
        if (outcome.kind !== 'ok') return rejected(res, outcome);
        renderSignIn(res, 200, outcome.client, outcome.params);
      },
    },
    {
      method: 'POST',
      path: '/oauth/authorize',
      handler: async ({ req, res, url }) => {
        // Every parameter is validated again from the query string the form posted to; the body carries
        // only the credentials, the form token and the cancel button.
        const outcome = validate(url.searchParams, store.state.clients);
        if (outcome.kind !== 'ok') return rejected(res, outcome);
        const type = (req.headers['content-type'] ?? '').split(';')[0]?.trim().toLowerCase();
        if (type !== 'application/x-www-form-urlencoded') {
          throw new HttpError(415, 'unsupported-media-type', 'the body must be application/x-www-form-urlencoded');
        }
        const form = new URLSearchParams((await readBody(req, MAX_FORM_BYTES)).toString('utf8'));
        const field = (name: string): string => {
          const all = form.getAll(name);
          return all.length === 1 ? (all[0] as string) : '';
        };
        const { client, params } = outcome;
        if (form.has('cancel')) {
          return redirect(res, callback(params.redirectUri, { error: 'access_denied', error_description: 'the user cancelled', state: params.state }));
        }
        if (!tokens.verify(field('form_token'), store.clock(), params)) {
          return renderSignIn(res, 400, client, params, { error: 'This sign-in form has expired or is not valid. Please try again.' });
        }
        const username = field('username');
        const password = field('password');
        const account =
          username.length <= MAX_CREDENTIAL_CHARS && password.length <= MAX_CREDENTIAL_CHARS
            ? store.state.accounts.find((a) => safeEqual(a.username, username))
            : undefined;
        // Always one constant-time comparison, so an unknown user takes as long as a wrong password.
        const passwordOk = safeEqual(account?.password ?? DECOY_PASSWORD, password);
        if (!account || !passwordOk) {
          return renderSignIn(res, 200, client, params, { error: BAD_CREDENTIALS, username: username.slice(0, MAX_CREDENTIAL_CHARS) });
        }
        const now = store.clock();
        const codes = store.state.authorizationCodes;
        for (let i = codes.length - 1; i >= 0; i--) if ((codes[i]?.expiresAt ?? 0) <= now) codes.splice(i, 1);
        const code = randomBytes(CODE_BYTES).toString('base64url');
        codes.push({
          code,
          clientId: params.clientId,
          redirectUri: params.redirectUri,
          codeChallenge: params.codeChallenge,
          codeChallengeMethod: 'S256',
          accountId: account.id,
          issuedAt: now,
          expiresAt: now + CODE_TTL_MS,
          used: false,
        });
        redirect(res, callback(params.redirectUri, { code, state: params.state }));
      },
    },
  ];
};
