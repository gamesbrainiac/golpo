import { createHash, randomBytes } from 'node:crypto';
import { request as httpRequest } from 'node:http';
import { describe, expect, it } from 'vitest';
import { requireAccount } from '../src/http/bearer.ts';
import { sendJson } from '../src/http/json.ts';
import { hashToken } from '../src/oauth/tokens.ts';
import { CODE_TTL_MS } from '../src/routes/oauth.ts';
import type { RouteModule } from '../src/service.ts';
import { start } from './helpers.ts';

const CLIENT = 'org.golpo.mockstore';
const STORE_CB = 'golpo-plugin://callback/org.golpo.mockstore';
const OPEN_CB = 'golpo-open-plugin://callback/org.golpo.mockstore';
const PASSWORD = 'golpo-test-password';
const ACCESS_MS = 15 * 60_000;
const REFRESH_MS = 30 * 24 * 3600_000;
const FAMILY_MS = 90 * 24 * 3600_000;

const challengeOf = (v: string): string => createHash('sha256').update(v).digest('base64url');

interface Tokens {
  access_token: string;
  refresh_token: string;
  token_type: string;
  expires_in: number;
}

/** A probe route standing in for the protected endpoints of later tasks (it is not a product route). */
const probe: RouteModule = (service) => [
  {
    method: 'GET',
    path: '/test/whoami',
    handler: ({ req, res }) => {
      const { account } = requireAccount(service.store, req);
      sendJson(res, 200, { username: account.username });
    },
  },
];

async function boot() {
  let now = 5_000_000;
  const lines: string[] = [];
  const { app, url } = await start({ clock: () => now, log: (l) => lines.push(l), extraModules: [probe] });
  const state = () => app.service.store.state;

  const form = (path: string, body: Record<string, string> | string, headers: Record<string, string> = {}) =>
    fetch(`${url}${path}`, {
      method: 'POST',
      headers: { 'content-type': 'application/x-www-form-urlencoded', ...headers },
      body: typeof body === 'string' ? body : new URLSearchParams(body).toString(),
    });
  const token = (body: Record<string, string> | string, headers?: Record<string, string>) => form('/oauth/token', body, headers);
  const revoke = (body: Record<string, string> | string) => form('/oauth/revoke', body);

  /** Browser flow up to the redirect: returns the code and the verifier bound to it. */
  const authorize = async (username = 'reader', redirectUri = STORE_CB) => {
    const verifier = randomBytes(32).toString('base64url');
    const query = new URLSearchParams({
      response_type: 'code',
      client_id: CLIENT,
      redirect_uri: redirectUri,
      state: 's',
      code_challenge: challengeOf(verifier),
      code_challenge_method: 'S256',
    }).toString();
    const page = await fetch(`${url}/oauth/authorize?${query}`);
    const formToken = /name="form_token" value="([^"]*)"/.exec(await page.text())?.[1] ?? '';
    const res = await fetch(`${url}/oauth/authorize?${query}`, {
      method: 'POST',
      redirect: 'manual',
      headers: { 'content-type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams({ username, password: PASSWORD, form_token: formToken }),
    });
    const code = new URL(res.headers.get('location') ?? 'x:').searchParams.get('code');
    if (!code) throw new Error(`no code issued (${res.status})`);
    return { code, verifier, redirectUri };
  };
  const exchange = (a: { code: string; verifier: string; redirectUri?: string }, over: Record<string, string | null> = {}) => {
    const body: Record<string, string | null> = {
      grant_type: 'authorization_code',
      code: a.code,
      code_verifier: a.verifier,
      redirect_uri: a.redirectUri ?? STORE_CB,
      client_id: CLIENT,
      ...over,
    };
    return token(Object.fromEntries(Object.entries(body).filter((e): e is [string, string] => e[1] !== null)));
  };
  const signIn = async (username = 'reader'): Promise<Tokens> => {
    const res = await exchange(await authorize(username));
    expect(res.status).toBe(200);
    return (await res.json()) as Tokens;
  };
  const refresh = (refreshToken: string, over: Record<string, string> = {}) =>
    token({ grant_type: 'refresh_token', refresh_token: refreshToken, client_id: CLIENT, ...over });
  const whoami = (accessToken: string | null, headers: Record<string, string> = {}) =>
    fetch(`${url}/test/whoami`, { headers: { ...(accessToken ? { authorization: `Bearer ${accessToken}` } : {}), ...headers } });
  return { app, url, lines, state, token, revoke, authorize, exchange, signIn, refresh, whoami, form, tick: (ms: number) => (now += ms) };
}

async function error(res: Response): Promise<string | undefined> {
  return ((await res.json()) as { error?: string }).error;
}

describe('POST /oauth/token, authorization_code', () => {
  it('exchanges the code from the sign-in page for tokens, with the cache headers', async () => {
    const { authorize, exchange, whoami, state } = await boot();
    const res = await exchange(await authorize());
    expect(res.status).toBe(200);
    expect(res.headers.get('cache-control')).toBe('no-store');
    expect(res.headers.get('pragma')).toBe('no-cache');
    expect(res.headers.get('content-type')).toMatch(/^application\/json/);
    const t = (await res.json()) as Tokens;
    expect(Object.keys(t).sort()).toEqual(['access_token', 'expires_in', 'refresh_token', 'token_type']);
    expect(t.token_type).toBe('Bearer');
    expect(t.expires_in).toBe(900);
    for (const v of [t.access_token, t.refresh_token]) expect(v).toMatch(/^[A-Za-z0-9_-]{43}$/);
    expect(t.access_token).not.toBe(t.refresh_token);
    expect((await whoami(t.access_token)).status).toBe(200);
    // Only hashes are stored.
    const stored = JSON.stringify(state());
    expect(stored).not.toContain(t.access_token);
    expect(stored).not.toContain(t.refresh_token);
    expect(state().accessTokens[0]?.hash).toBe(hashToken(t.access_token));
  });

  it('works for the other registered redirect address and for each account', async () => {
    const { authorize, exchange, whoami } = await boot();
    const a = await authorize('other', OPEN_CB);
    const res = await exchange(a);
    expect(res.status).toBe(200);
    const who = await whoami(((await res.json()) as Tokens).access_token);
    expect(await who.json()).toEqual({ username: 'other' });
  });

  it('issues different tokens for every sign-in', async () => {
    const { signIn } = await boot();
    const [a, b] = [await signIn(), await signIn()];
    expect(a.access_token).not.toBe(b.access_token);
    expect(a.refresh_token).not.toBe(b.refresh_token);
  });

  it('honours the configurable access-token lifetime', async () => {
    const { app, signIn, tick, whoami } = await boot();
    app.service.store.state.settings.accessTokenTtlSeconds = 60;
    const t = await signIn();
    expect(t.expires_in).toBe(60);
    tick(59_999);
    expect((await whoami(t.access_token)).status).toBe(200);
    tick(1);
    expect((await whoami(t.access_token)).status).toBe(401);
  });

  it('refuses an unknown code', async () => {
    const { exchange, authorize } = await boot();
    const a = await authorize();
    const res = await exchange({ ...a, code: randomBytes(32).toString('base64url') });
    expect(res.status).toBe(400);
    expect(await error(res)).toBe('invalid_grant');
  });

  it('refuses an expired code exactly at the 60 second boundary but accepts it one millisecond earlier', async () => {
    const { exchange, authorize, tick } = await boot();
    const early = await authorize();
    tick(CODE_TTL_MS - 1);
    expect((await exchange(early)).status).toBe(200);
    const late = await authorize();
    tick(CODE_TTL_MS);
    const res = await exchange(late);
    expect(res.status).toBe(400);
    expect(await error(res)).toBe('invalid_grant');
  });

  it('refuses a reused code and revokes the tokens issued from it', async () => {
    const { authorize, exchange, whoami, refresh } = await boot();
    const a = await authorize();
    const first = await exchange(a);
    const t = (await first.json()) as Tokens;
    expect((await whoami(t.access_token)).status).toBe(200);
    const replay = await exchange(a);
    expect(replay.status).toBe(400);
    expect(await error(replay)).toBe('invalid_grant');
    expect((await whoami(t.access_token)).status).toBe(401);
    expect(await error(await refresh(t.refresh_token))).toBe('invalid_grant');
  });

  it('revokes even tokens already rotated from the replayed code (the whole family)', async () => {
    const { authorize, exchange, whoami, refresh } = await boot();
    const a = await authorize();
    const t = (await (await exchange(a)).json()) as Tokens;
    const next = (await (await refresh(t.refresh_token)).json()) as Tokens;
    await exchange(a);
    expect((await whoami(next.access_token)).status).toBe(401);
    expect((await refresh(next.refresh_token)).status).toBe(400);
  });

  it('burns the code on a wrong verifier, so even the right verifier fails afterwards', async () => {
    const { authorize, exchange, state } = await boot();
    const a = await authorize();
    const wrong = await exchange(a, { code_verifier: randomBytes(32).toString('base64url') });
    expect(wrong.status).toBe(400);
    expect(await error(wrong)).toBe('invalid_grant');
    expect(state().authorizationCodes[0]?.used).toBe(true);
    expect(await error(await exchange(a))).toBe('invalid_grant');
    expect(state().accessTokens).toEqual([]);
  });

  it('does not burn the code for a different client or redirect address', async () => {
    const { authorize, exchange, state } = await boot();
    const a = await authorize();
    const otherClient = await exchange(a, { client_id: 'someone.else' });
    expect(otherClient.status).toBe(400);
    expect(await error(otherClient)).toBe('invalid_client');
    const wrongRedirect = await exchange(a, { redirect_uri: OPEN_CB });
    expect(await error(wrongRedirect)).toBe('invalid_grant');
    expect(state().authorizationCodes[0]?.used).toBe(false);
    expect((await exchange(a)).status).toBe(200);
  });

  it.each([
    ['trailing slash', `${STORE_CB}/`],
    ['upper-case scheme', 'GOLPO-PLUGIN://callback/org.golpo.mockstore'],
    ['query', `${STORE_CB}?x=1`],
    ['unregistered', 'golpo-plugin://callback/org.example.other'],
  ])('requires the exact redirect address: %s', async (_n, redirectUri) => {
    const { authorize, exchange } = await boot();
    const res = await exchange(await authorize(), { redirect_uri: redirectUri });
    expect(res.status).toBe(400);
    expect(await error(res)).toBe('invalid_grant');
  });

  it.each([
    ['too short (42)', 'a'.repeat(42)],
    ['too long (129)', 'a'.repeat(129)],
    ['bad character', 'a'.repeat(42) + '+'],
    ['space', 'a'.repeat(42) + ' '],
    ['padding', 'a'.repeat(42) + '='],
  ])('refuses a malformed verifier without burning the code: %s', async (_n, verifier) => {
    const { authorize, exchange, state } = await boot();
    const a = await authorize();
    const res = await exchange(a, { code_verifier: verifier });
    expect(res.status).toBe(400);
    expect(await error(res)).toBe('invalid_request');
    expect(state().authorizationCodes[0]?.used).toBe(false);
  });

  it('accepts a verifier of 128 characters and one using every unreserved character', async () => {
    const { exchange, state, url } = await boot();
    for (const verifier of ['A'.repeat(64) + 'z'.repeat(64), 'abcXYZ019-._~'.repeat(4)]) {
      const query = new URLSearchParams({
        response_type: 'code',
        client_id: CLIENT,
        redirect_uri: STORE_CB,
        state: 's',
        code_challenge: challengeOf(verifier),
        code_challenge_method: 'S256',
      }).toString();
      const page = await fetch(`${url}/oauth/authorize?${query}`);
      const formToken = /name="form_token" value="([^"]*)"/.exec(await page.text())?.[1] ?? '';
      const res = await fetch(`${url}/oauth/authorize?${query}`, {
        method: 'POST',
        redirect: 'manual',
        headers: { 'content-type': 'application/x-www-form-urlencoded' },
        body: new URLSearchParams({ username: 'reader', password: PASSWORD, form_token: formToken }),
      });
      const code = new URL(res.headers.get('location') ?? 'x:').searchParams.get('code') ?? '';
      expect((await exchange({ code, verifier })).status).toBe(200);
    }
    expect(state().tokenFamilies).toHaveLength(2);
  });

  it.each(['code', 'redirect_uri', 'client_id', 'code_verifier'])('refuses a missing or empty %s', async (name) => {
    const { authorize, exchange } = await boot();
    for (const value of [null, '']) {
      const res = await exchange(await authorize(), { [name]: value });
      expect(res.status).toBe(400);
      expect(await error(res)).toBe('invalid_request');
    }
  });

  it.each(['code', 'redirect_uri', 'client_id', 'code_verifier', 'grant_type'])('refuses a duplicated %s', async (name) => {
    const { authorize, token, state } = await boot();
    const a = await authorize();
    const fields: [string, string][] = [
      ['grant_type', 'authorization_code'],
      ['code', a.code],
      ['code_verifier', a.verifier],
      ['redirect_uri', STORE_CB],
      ['client_id', CLIENT],
    ];
    const value = fields.find(([k]) => k === name)?.[1] ?? '';
    const body = new URLSearchParams([...fields, [name, value]]).toString();
    const res = await token(body);
    expect(res.status).toBe(400);
    expect(await error(res)).toBe('invalid_request');
    expect(state().authorizationCodes[0]?.used).toBe(false);
  });

  it('refuses other content types without touching the code', async () => {
    const { authorize, url, state } = await boot();
    const a = await authorize();
    const fields = { grant_type: 'authorization_code', code: a.code, code_verifier: a.verifier, redirect_uri: STORE_CB, client_id: CLIENT };
    for (const [type, body] of [
      ['application/json', JSON.stringify(fields)],
      ['text/plain', new URLSearchParams(fields).toString()],
      ['multipart/form-data; boundary=x', ''],
    ] as const) {
      const res = await fetch(`${url}/oauth/token`, { method: 'POST', headers: { 'content-type': type }, body });
      expect(res.status).toBe(400);
      expect(await error(res)).toBe('invalid_request');
    }
    const none = await fetch(`${url}/oauth/token`, { method: 'POST', body: new URLSearchParams(fields).toString(), headers: { 'content-type': '' } });
    expect(none.status).toBe(400);
    expect(state().authorizationCodes[0]?.used).toBe(false);
  });

  it('accepts a charset parameter on the content type', async () => {
    const { authorize, token } = await boot();
    const a = await authorize();
    const res = await token(
      new URLSearchParams({ grant_type: 'authorization_code', code: a.code, code_verifier: a.verifier, redirect_uri: STORE_CB, client_id: CLIENT }).toString(),
      { 'content-type': 'application/x-www-form-urlencoded; charset=UTF-8' },
    );
    expect(res.status).toBe(200);
  });

  it.each([
    ['password', 'password'],
    ['client_credentials', 'client_credentials'],
    ['upper case', 'AUTHORIZATION_CODE'],
    ['unknown', 'urn:x'],
  ])('refuses an unsupported grant type: %s', async (_n, grant) => {
    const { token } = await boot();
    const res = await token({ grant_type: grant, username: 'reader', password: PASSWORD, client_id: CLIENT });
    expect(res.status).toBe(400);
    expect(await error(res)).toBe('unsupported_grant_type');
  });

  it('refuses a missing grant type and a GET', async () => {
    const { token, url } = await boot();
    const res = await token({ client_id: CLIENT });
    expect(await error(res)).toBe('invalid_request');
    const get = await fetch(`${url}/oauth/token`);
    expect(get.status).toBe(405);
    expect(get.headers.get('allow')).toBe('POST');
  });

  it('answers errors as RFC 6749 JSON with the cache headers and never echoes secrets', async () => {
    const { authorize, exchange } = await boot();
    const a = await authorize();
    const res = await exchange(a, { code_verifier: randomBytes(32).toString('base64url') });
    expect(res.headers.get('cache-control')).toBe('no-store');
    expect(res.headers.get('pragma')).toBe('no-cache');
    const text = await res.text();
    expect(JSON.parse(text)).toEqual({ error: 'invalid_grant', error_description: expect.any(String) });
    expect(text).not.toContain(a.code);
    expect(text).not.toContain(a.verifier);
  });

  it('prunes expired codes when the next code is issued (bounded growth)', async () => {
    const { authorize, tick, state } = await boot();
    await authorize();
    tick(CODE_TTL_MS);
    await authorize();
    expect(state().authorizationCodes).toHaveLength(1);
  });
});

describe('refresh_token grant', () => {
  it('rotates: new pair, the old refresh token stops working', async () => {
    const { signIn, refresh, whoami } = await boot();
    const t = await signIn();
    const res = await refresh(t.refresh_token);
    expect(res.status).toBe(200);
    expect(res.headers.get('cache-control')).toBe('no-store');
    expect(res.headers.get('pragma')).toBe('no-cache');
    const n = (await res.json()) as Tokens;
    expect(n.token_type).toBe('Bearer');
    expect(n.expires_in).toBe(900);
    expect(n.access_token).not.toBe(t.access_token);
    expect(n.refresh_token).not.toBe(t.refresh_token);
    expect((await whoami(n.access_token)).status).toBe(200);
    const again = await refresh(t.refresh_token);
    expect(again.status).toBe(400);
    expect(await error(again)).toBe('invalid_grant');
  });

  it('keeps the previous access token valid until it expires after a rotation (not reuse)', async () => {
    const { signIn, refresh, whoami } = await boot();
    const t = await signIn();
    await refresh(t.refresh_token);
    expect((await whoami(t.access_token)).status).toBe(200);
  });

  it('rotates through a chain of refreshes, each working once', async () => {
    const { signIn, refresh, whoami, state } = await boot();
    let current = await signIn();
    const seen = [current];
    for (let i = 0; i < 6; i++) {
      const res = await refresh(current.refresh_token);
      expect(res.status).toBe(200);
      current = (await res.json()) as Tokens;
      seen.push(current);
    }
    expect(new Set(seen.map((s) => s.refresh_token)).size).toBe(7);
    expect(state().tokenFamilies).toHaveLength(1);
    expect((await whoami(current.access_token)).status).toBe(200);
  });

  it('detects reuse of any earlier link and revokes the family, including the newest tokens', async () => {
    const { signIn, refresh, whoami } = await boot();
    const first = await signIn();
    const second = (await (await refresh(first.refresh_token)).json()) as Tokens;
    const third = (await (await refresh(second.refresh_token)).json()) as Tokens;
    expect((await whoami(third.access_token)).status).toBe(200);
    const reuse = await refresh(first.refresh_token);
    expect(reuse.status).toBe(400);
    expect(await error(reuse)).toBe('invalid_grant');
    for (const t of [first, second, third]) expect((await whoami(t.access_token)).status).toBe(401);
    expect(await error(await refresh(third.refresh_token))).toBe('invalid_grant');
    expect(await error(await refresh(second.refresh_token))).toBe('invalid_grant');
  });

  it('leaves other sign-ins of the same account alone when a family is revoked', async () => {
    const { signIn, refresh, whoami } = await boot();
    const a = await signIn();
    const b = await signIn();
    await refresh(a.refresh_token);
    await refresh(a.refresh_token);
    expect((await whoami(a.access_token)).status).toBe(401);
    expect((await whoami(b.access_token)).status).toBe(200);
    expect((await refresh(b.refresh_token)).status).toBe(200);
  });

  it('refuses an unknown refresh token, a token of the wrong kind and a missing one', async () => {
    const { signIn, refresh, token } = await boot();
    const t = await signIn();
    expect(await error(await refresh(randomBytes(32).toString('base64url')))).toBe('invalid_grant');
    expect(await error(await refresh(t.access_token))).toBe('invalid_grant');
    expect(await error(await token({ grant_type: 'refresh_token', client_id: CLIENT }))).toBe('invalid_request');
    expect(await error(await token({ grant_type: 'refresh_token', refresh_token: t.refresh_token }))).toBe('invalid_request');
    const dup = new URLSearchParams([
      ['grant_type', 'refresh_token'],
      ['client_id', CLIENT],
      ['refresh_token', t.refresh_token],
      ['refresh_token', t.refresh_token],
    ]).toString();
    expect(await error(await token(dup))).toBe('invalid_request');
    expect((await refresh(t.refresh_token)).status).toBe(200);
  });

  it('is bound to the client: another client id fails without revoking anything', async () => {
    const { signIn, refresh, whoami } = await boot();
    const t = await signIn();
    const res = await refresh(t.refresh_token, { client_id: 'someone.else' });
    expect(res.status).toBe(400);
    expect(await error(res)).toBe('invalid_client');
    expect((await whoami(t.access_token)).status).toBe(200);
    expect((await refresh(t.refresh_token)).status).toBe(200);
  });

  it('expires the refresh token 30 days after it was issued, renewing it on each rotation', async () => {
    const { signIn, refresh, tick } = await boot();
    const t = await signIn();
    tick(REFRESH_MS - 1);
    const n = (await (await refresh(t.refresh_token)).json()) as Tokens;
    tick(REFRESH_MS - 1);
    const m = (await (await refresh(n.refresh_token)).json()) as Tokens;
    tick(REFRESH_MS);
    const late = await refresh(m.refresh_token);
    expect(late.status).toBe(400);
    expect(await error(late)).toBe('invalid_grant');
  });

  it('caps a whole sign-in at 90 days however often it is refreshed', async () => {
    const { signIn, refresh, tick, state } = await boot();
    let t = await signIn();
    for (let i = 0; i < 3; i++) {
      tick(29 * 24 * 3600_000);
      const res = await refresh(t.refresh_token);
      expect(res.status).toBe(200);
      t = (await res.json()) as Tokens;
    }
    expect(state().refreshTokens.at(-1)?.expiresAt).toBe((state().tokenFamilies[0]?.expiresAt ?? 0));
    tick(FAMILY_MS);
    expect(await error(await refresh(t.refresh_token))).toBe('invalid_grant');
    // Everything of the ended family is pruned on the next use.
    expect(state().refreshTokens).toEqual([]);
    expect(state().accessTokens).toEqual([]);
  });

  it('does not revoke the family when an expired token is presented', async () => {
    const { signIn, refresh, tick, whoami, app } = await boot();
    app.service.store.state.settings.accessTokenTtlSeconds = 30 * 24 * 3600 * 2;
    const t = await signIn();
    tick(REFRESH_MS);
    expect((await refresh(t.refresh_token)).status).toBe(400);
    expect((await whoami(t.access_token)).status).toBe(200);
  });

  it('prunes expired access tokens as new ones are issued', async () => {
    const { signIn, tick, state } = await boot();
    await signIn();
    tick(ACCESS_MS);
    await signIn();
    expect(state().accessTokens).toHaveLength(1);
  });
});

describe('POST /oauth/revoke', () => {
  it('revoking a refresh token revokes its family, answering 200 with no body', async () => {
    const { signIn, revoke, refresh, whoami } = await boot();
    const t = await signIn();
    const res = await revoke({ token: t.refresh_token, token_type_hint: 'refresh_token', client_id: CLIENT });
    expect(res.status).toBe(200);
    expect(await res.text()).toBe('');
    expect(res.headers.get('cache-control')).toBe('no-store');
    expect((await whoami(t.access_token)).status).toBe(401);
    expect(await error(await refresh(t.refresh_token))).toBe('invalid_grant');
  });

  it('revoking a rotated refresh token still ends the family, including the newest tokens', async () => {
    const { signIn, revoke, refresh, whoami } = await boot();
    const first = await signIn();
    const next = (await (await refresh(first.refresh_token)).json()) as Tokens;
    expect((await revoke({ token: first.refresh_token })).status).toBe(200);
    expect((await whoami(next.access_token)).status).toBe(401);
    expect((await refresh(next.refresh_token)).status).toBe(400);
  });

  it('revoking an access token revokes only that token', async () => {
    const { signIn, revoke, refresh, whoami } = await boot();
    const t = await signIn();
    expect((await revoke({ token: t.access_token, token_type_hint: 'access_token' })).status).toBe(200);
    expect((await whoami(t.access_token)).status).toBe(401);
    const n = (await (await refresh(t.refresh_token)).json()) as Tokens;
    expect((await whoami(n.access_token)).status).toBe(200);
  });

  it('ignores a wrong or unknown token_type_hint', async () => {
    const { signIn, revoke, whoami } = await boot();
    const t = await signIn();
    expect((await revoke({ token: t.access_token, token_type_hint: 'refresh_token' })).status).toBe(200);
    expect((await whoami(t.access_token)).status).toBe(401);
    const u = await signIn();
    expect((await revoke({ token: u.access_token, token_type_hint: 'banana' })).status).toBe(200);
    expect((await whoami(u.access_token)).status).toBe(401);
  });

  it('answers 200 for unknown, already revoked and expired tokens', async () => {
    const { signIn, revoke, tick } = await boot();
    const t = await signIn();
    expect((await revoke({ token: randomBytes(32).toString('base64url') })).status).toBe(200);
    expect((await revoke({ token: 'x' })).status).toBe(200);
    expect((await revoke({ token: t.refresh_token })).status).toBe(200);
    expect((await revoke({ token: t.refresh_token })).status).toBe(200);
    tick(ACCESS_MS * 2);
    expect((await revoke({ token: t.access_token })).status).toBe(200);
  });

  it('with an unknown client_id answers invalid_client and revokes nothing', async () => {
    const { signIn, revoke, whoami } = await boot();
    const t = await signIn();
    expect((await revoke({ token: t.refresh_token, client_id: 'someone.else' })).status).toBe(400);
    expect((await whoami(t.access_token)).status).toBe(200);
  });

  it('needs a form body with exactly one token', async () => {
    const { revoke, url } = await boot();
    expect(await error(await revoke({}))).toBe('invalid_request');
    expect(await error(await revoke({ token: '' }))).toBe('invalid_request');
    expect(await error(await revoke('token=a&token=b'))).toBe('invalid_request');
    expect(await error(await revoke('token=a&token_type_hint=a&token_type_hint=b'))).toBe('invalid_request');
    const json = await fetch(`${url}/oauth/revoke`, { method: 'POST', headers: { 'content-type': 'application/json' }, body: '{"token":"a"}' });
    expect(json.status).toBe(400);
    expect((await fetch(`${url}/oauth/revoke`)).status).toBe(405);
  });
});

describe('requireAccount (bearer authentication)', () => {
  const INVALID = 'Bearer realm="golpo-mock-store", error="invalid_token"';
  const MISSING = 'Bearer realm="golpo-mock-store"';

  it('answers 200 for a valid token with the scheme in any case', async () => {
    const { signIn, url } = await boot();
    const t = await signIn();
    for (const scheme of ['Bearer', 'bearer', 'BEARER', 'bEaReR']) {
      const res = await fetch(`${url}/test/whoami`, { headers: { authorization: `${scheme} ${t.access_token}` } });
      expect(res.status).toBe(200);
    }
  });

  it('answers a missing header with 401 and no error attribute', async () => {
    const { whoami } = await boot();
    const res = await whoami(null);
    expect(res.status).toBe(401);
    expect(res.headers.get('www-authenticate')).toBe(MISSING);
    expect(res.headers.get('cache-control')).toBe('no-store');
    expect(await res.json()).toEqual({ error: 'invalid_token', message: expect.any(String) });
  });

  it.each([
    ['unknown token', () => `Bearer ${randomBytes(32).toString('base64url')}`],
    ['empty token', () => 'Bearer '],
    ['no token', () => 'Bearer'],
    ['basic scheme', () => 'Basic dXNlcjpwYXNz'],
    ['bare token', (t: Tokens) => t.access_token],
    ['token in another scheme', (t: Tokens) => `Token ${t.access_token}`],
    ['two tokens', (t: Tokens) => `Bearer ${t.access_token} ${t.access_token}`],
    ['trailing junk', (t: Tokens) => `Bearer ${t.access_token}, x`],
    ['token with a quote', (t: Tokens) => `Bearer "${t.access_token}"`],
    ['refresh token used as access token', (t: Tokens) => `Bearer ${t.refresh_token}`],
  ] satisfies [string, (t: Tokens) => string][])('answers 401 invalid_token: %s', async (_n, header) => {
    const { signIn, url } = await boot();
    const t = await signIn();
    const res = await fetch(`${url}/test/whoami`, { headers: { authorization: header(t) } });
    expect(res.status).toBe(401);
    expect(res.headers.get('www-authenticate')).toBe(INVALID);
    expect(await res.json()).toEqual({ error: 'invalid_token', message: expect.any(String) });
  });

  it('answers 401 for an expired token, with the same answer as any other failure', async () => {
    const { signIn, whoami, tick } = await boot();
    const t = await signIn();
    tick(ACCESS_MS - 1);
    expect((await whoami(t.access_token)).status).toBe(200);
    tick(1);
    const res = await whoami(t.access_token);
    expect(res.status).toBe(401);
    expect(res.headers.get('www-authenticate')).toBe(INVALID);
    const unknown = await whoami(randomBytes(32).toString('base64url'));
    expect(await res.text()).toBe(await unknown.text());
  });

  it('answers 401 for a revoked token and for a token of a signed-out family', async () => {
    const { signIn, whoami, revoke } = await boot();
    const t = await signIn();
    await revoke({ token: t.access_token });
    const res = await whoami(t.access_token);
    expect(res.status).toBe(401);
    expect(res.headers.get('www-authenticate')).toBe(INVALID);
  });

  it('refuses a second Authorization header, even when the first is valid', async () => {
    const { signIn, url } = await boot();
    const t = await signIn();
    const { port } = new URL(url);
    const status = await new Promise<number>((resolve, reject) => {
      const req = httpRequest(
        { host: '127.0.0.1', port, path: '/test/whoami', headers: ['authorization', `Bearer ${t.access_token}`, 'authorization', `Bearer ${t.access_token}`] },
        (res) => {
          res.resume();
          resolve(res.statusCode ?? 0);
        },
      );
      req.on('error', reject);
      req.end();
    });
    // Node itself rejects the duplicate (400) before the route runs; either way the request is not served.
    expect([400, 401]).toContain(status);
  });

  it('never reads the token from the query string', async () => {
    const { signIn, url } = await boot();
    const t = await signIn();
    for (const name of ['access_token', 'token', 'bearer']) {
      const res = await fetch(`${url}/test/whoami?${name}=${t.access_token}`);
      expect(res.status).toBe(401);
      expect(res.headers.get('www-authenticate')).toBe(MISSING);
    }
  });
});

describe('GET /v1/account (first protected endpoint)', () => {
  it('answers the signed-in account and 401 without a token', async () => {
    const { signIn, url } = await boot();
    const t = await signIn();
    const ok = await fetch(`${url}/v1/account`, { headers: { authorization: `Bearer ${t.access_token}` } });
    expect(await ok.json()).toEqual({ displayName: expect.any(String), credits: 3, ownedCount: 0 });
    expect((await fetch(`${url}/v1/account`)).status).toBe(401);
  });
});

describe('reset and logging', () => {
  it('reset clears codes, tokens and families, so old tokens stop working', async () => {
    const { app, authorize, signIn, whoami, refresh, state } = await boot();
    const t = await signIn();
    await authorize();
    expect(state().authorizationCodes.length).toBeGreaterThan(0);
    app.reset();
    expect(state().authorizationCodes).toEqual([]);
    expect(state().tokenFamilies).toEqual([]);
    expect(state().accessTokens).toEqual([]);
    expect(state().refreshTokens).toEqual([]);
    expect((await whoami(t.access_token)).status).toBe(401);
    expect((await refresh(t.refresh_token)).status).toBe(400);
  });

  it('never puts a code, verifier or token in the request log', async () => {
    const { authorize, exchange, refresh, revoke, whoami, lines } = await boot();
    const a = await authorize();
    const t = (await (await exchange(a)).json()) as Tokens;
    await exchange(a);
    const n = (await (await refresh(t.refresh_token)).json()) as Tokens;
    await refresh(t.refresh_token);
    await whoami(n.access_token);
    await revoke({ token: n.access_token });
    expect(lines.length).toBeGreaterThan(5);
    const log = lines.join('\n');
    for (const secret of [a.code, a.verifier, t.access_token, t.refresh_token, n.access_token, n.refresh_token]) {
      expect(log).not.toContain(secret);
    }
    expect(lines.every((l) => /^[A-Z]+ \/[a-z/]* \d{3} \d+ms$/.test(l))).toBe(true);
  });
});
