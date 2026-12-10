import { createHash, randomBytes } from 'node:crypto';
import { describe, expect, it } from 'vitest';
import { escapeHtml } from '../src/http/html.ts';
import { FormTokens } from '../src/oauth/form-token.ts';
import { PAGE_CSS } from '../src/oauth/page.ts';
import { CODE_TTL_MS } from '../src/routes/oauth.ts';
import { start } from './helpers.ts';

const CLIENT = 'org.golpo.mockstore';
const STORE_CB = 'golpo-plugin://callback/org.golpo.mockstore';
const OPEN_CB = 'golpo-open-plugin://callback/org.golpo.mockstore';
const PASSWORD = 'golpo-test-password';

const challengeOf = (verifier: string): string => createHash('sha256').update(verifier).digest('base64url');

interface Req {
  response_type?: string | null;
  client_id?: string | null;
  redirect_uri?: string | null;
  state?: string | null;
  code_challenge?: string | null;
  code_challenge_method?: string | null;
}

function query(over: Req = {}): string {
  const base: Record<string, string | null | undefined> = {
    response_type: 'code',
    client_id: CLIENT,
    redirect_uri: STORE_CB,
    state: 'st-1',
    code_challenge: challengeOf('v'.repeat(43)),
    code_challenge_method: 'S256',
    ...over,
  };
  const p = new URLSearchParams();
  for (const [k, v] of Object.entries(base)) if (v !== null && v !== undefined) p.set(k, v);
  return p.toString();
}

async function boot() {
  let now = 1_000_000;
  const { app, url } = await start({ clock: () => now });
  const get = (q: string) => fetch(`${url}/oauth/authorize?${q}`, { redirect: 'manual' });
  const post = (q: string, form: Record<string, string>) =>
    fetch(`${url}/oauth/authorize?${q}`, {
      method: 'POST',
      redirect: 'manual',
      headers: { 'content-type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams(form),
    });
  const tokenOf = (html: string): string => /name="form_token" value="([^"]*)"/.exec(html)?.[1] ?? '';
  /** Opens the page and submits credentials, as a browser would. */
  const signIn = async (over: Req = {}, creds: Record<string, string> = { username: 'reader', password: PASSWORD }) => {
    const q = query(over);
    const page = await get(q);
    return post(q, { ...creds, form_token: tokenOf(await page.text()) });
  };
  return { app, url, get, post, tokenOf, signIn, tick: (ms: number) => (now += ms), now: () => now };
}

const loc = (res: Response): URL => new URL(res.headers.get('location') ?? 'invalid:');

describe('GET /oauth/authorize', () => {
  it('renders the sign-in page for a valid request', async () => {
    const { get } = await boot();
    const res = await get(query());
    expect(res.status).toBe(200);
    expect(res.headers.get('content-type')).toBe('text/html; charset=utf-8');
    const html = await res.text();
    expect(html).toContain('Test store');
    expect(html).toContain('<form method="post"');
  });

  it.each([
    ['unknown client', { client_id: 'nobody' }],
    ['missing client', { client_id: null }],
    ['unregistered redirect address', { redirect_uri: 'golpo-plugin://callback/org.example.other' }],
    ['missing redirect address', { redirect_uri: null }],
    ['prefix of a registered address', { redirect_uri: 'golpo-plugin://callback/org.golpo.mockstor' }],
    ['suffix after a registered address', { redirect_uri: `${STORE_CB}x` }],
    ['extra path', { redirect_uri: `${STORE_CB}/x` }],
    ['trailing slash', { redirect_uri: `${STORE_CB}/` }],
    ['extra query', { redirect_uri: `${STORE_CB}?a=b` }],
    ['fragment', { redirect_uri: `${STORE_CB}#x` }],
    ['scheme in upper case', { redirect_uri: 'GOLPO-PLUGIN://callback/org.golpo.mockstore' }],
    ['host in upper case', { redirect_uri: 'golpo-plugin://CALLBACK/org.golpo.mockstore' }],
    ['plugin id in upper case', { redirect_uri: 'golpo-plugin://callback/org.golpo.MockStore' }],
    ['different plugin id', { redirect_uri: 'golpo-plugin://callback/org.golpo.librivox' }],
    ['https address', { redirect_uri: 'https://callback/org.golpo.mockstore' }],
    ['http address', { redirect_uri: 'http://example.com/cb' }],
    ['leading space', { redirect_uri: ` ${STORE_CB}` }],
    ['percent-encoded id', { redirect_uri: 'golpo-plugin://callback/org.golpo.mockstor%65' }],
  ] satisfies [string, Req][])('shows an error page and never redirects: %s', async (_name, over) => {
    const { get, app } = await boot();
    const res = await get(query(over));
    expect(res.status).toBe(400);
    expect(res.headers.get('location')).toBeNull();
    const html = await res.text();
    expect(html).toMatch(/Invalid request/);
    expect(html).not.toContain('<form');
    expect(app.service.store.state.authorizationCodes).toEqual([]);
  });

  it('does not echo the redirect address into the error page', async () => {
    const { get } = await boot();
    const html = await (await get(query({ redirect_uri: 'https://evil.example/<script>x</script>' }))).text();
    expect(html).not.toContain('evil.example');
  });

  it('refuses a client_id or redirect_uri given twice', async () => {
    const { get } = await boot();
    for (const extra of [`&client_id=${CLIENT}`, `&redirect_uri=${encodeURIComponent(OPEN_CB)}`]) {
      const res = await get(query() + extra);
      expect(res.status).toBe(400);
      expect(res.headers.get('location')).toBeNull();
    }
  });

  it.each([
    ['response_type token', { response_type: 'token' }, 'unsupported_response_type'],
    ['missing response_type', { response_type: null }, 'unsupported_response_type'],
    ['missing state', { state: null }, 'invalid_request'],
    ['empty state', { state: '' }, 'invalid_request'],
    ['state with a control character', { state: 'a\nb' }, 'invalid_request'],
    ['overlong state', { state: 'a'.repeat(513) }, 'invalid_request'],
    ['missing challenge', { code_challenge: null }, 'invalid_request'],
    ['short challenge', { code_challenge: 'abc' }, 'invalid_request'],
    ['challenge with a bad character', { code_challenge: '+'.repeat(43) }, 'invalid_request'],
    ['padded challenge', { code_challenge: challengeOf('x') + '=' }, 'invalid_request'],
    ['method plain', { code_challenge_method: 'plain' }, 'invalid_request'],
    ['method s256 in lower case', { code_challenge_method: 's256' }, 'invalid_request'],
    ['missing method', { code_challenge_method: null }, 'invalid_request'],
  ] satisfies [string, Req, string][])('redirects the error to the registered address: %s', async (_name, over, error) => {
    const { get, app } = await boot();
    const res = await get(query(over));
    expect(res.status).toBe(303);
    const to = loc(res);
    expect(`${to.protocol}//${to.host}${to.pathname}`).toBe(STORE_CB);
    expect(to.searchParams.get('error')).toBe(error);
    expect(to.searchParams.get('code')).toBeNull();
    const given = (over as Req).state;
    const state = given === undefined ? 'st-1' : given;
    if (state && /^[\x20-\x7e]{1,512}$/.test(state)) expect(to.searchParams.get('state')).toBe(state);
    else expect(to.searchParams.has('state')).toBe(false);
    expect(app.service.store.state.authorizationCodes).toEqual([]);
  });

  it('ignores scope and unknown parameters and drops them from the form action', async () => {
    const { get } = await boot();
    const html = await (await get(query() + '&scope=all&evil=%22%3E%3Cscript%3E')).text();
    expect(html).not.toContain('evil');
    expect(html).not.toContain('scope');
  });
});

describe('POST /oauth/authorize', () => {
  it.each([
    ['store flavour', STORE_CB],
    ['open flavour', OPEN_CB],
  ])('signs in end to end and redirects to the %s callback', async (_n, redirect_uri) => {
    const { signIn, app, now } = await boot();
    const verifier = randomBytes(32).toString('base64url');
    const res = await signIn({ redirect_uri, state: 'x y&z=1', code_challenge: challengeOf(verifier) });
    expect(res.status).toBe(303);
    const to = loc(res);
    expect(`${to.protocol}//${to.host}${to.pathname}`).toBe(redirect_uri);
    expect(to.searchParams.get('state')).toBe('x y&z=1');
    expect(res.headers.get('location')?.startsWith(`${redirect_uri}?`)).toBe(true);
    const code = to.searchParams.get('code') ?? '';
    expect(code).toMatch(/^[A-Za-z0-9_-]{43}$/);
    const stored = app.service.store.state.authorizationCodes;
    const account = app.service.store.state.accounts.find((a) => a.username === 'reader');
    expect(stored).toEqual([
      {
        code,
        clientId: CLIENT,
        redirectUri: redirect_uri,
        codeChallenge: challengeOf(verifier),
        codeChallengeMethod: 'S256',
        accountId: account?.id,
        issuedAt: now(),
        expiresAt: now() + 60_000,
        used: false,
      },
    ]);
    expect(CODE_TTL_MS).toBe(60_000);
    expect(res.headers.get('cache-control')).toBe('no-store');
    expect(res.headers.get('referrer-policy')).toBe('no-referrer');
  });

  it('issues a different unguessable code each time and prunes expired ones', async () => {
    const { signIn, app, tick } = await boot();
    const codes = new Set<string>();
    for (let i = 0; i < 5; i++) codes.add(loc(await signIn()).searchParams.get('code') ?? '');
    expect(codes.size).toBe(5);
    expect(app.service.store.state.authorizationCodes).toHaveLength(5);
    tick(CODE_TTL_MS + 1);
    await signIn();
    expect(app.service.store.state.authorizationCodes).toHaveLength(1);
  });

  it.each([
    ['wrong password', { username: 'reader', password: 'nope' }],
    ['unknown user', { username: 'nobody', password: PASSWORD }],
    ['empty credentials', { username: '', password: '' }],
    ['overlong password', { username: 'reader', password: 'x'.repeat(5000) }],
    ['password of another user is not enough', { username: 'reader', password: 'other' }],
  ])('shows the same error and issues no code: %s', async (_n, creds) => {
    const { signIn, app } = await boot();
    const res = await signIn({}, creds);
    expect(res.status).toBe(200);
    expect(res.headers.get('location')).toBeNull();
    const html = await res.text();
    expect(html).toContain('The username or password is incorrect.');
    expect(html).toContain('role="alert"');
    expect(html).not.toContain(PASSWORD);
    expect(/id="password"[^>]*value=/.test(html)).toBe(false);
    expect(app.service.store.state.authorizationCodes).toEqual([]);
  });

  it('answers an unknown user exactly like a wrong password (apart from the fresh token and the echoed name)', async () => {
    const { signIn } = await boot();
    const strip = (h: string) =>
      h.replace(/name="form_token" value="[^"]*"/, '').replace(/value="[^"]*"/, '').replace(/nonce="[^"]*"/, '');
    const a = await (await signIn({}, { username: 'reader', password: 'nope' })).text();
    const b = await (await signIn({}, { username: 'nobody', password: 'nope' })).text();
    expect(strip(a)).toBe(strip(b));
  });

  it('keeps the request parameters on the re-rendered page and gives a fresh working token', async () => {
    const { signIn, post, tokenOf } = await boot();
    const res = await signIn({ redirect_uri: OPEN_CB, state: 'keep-me' }, { username: 'reader', password: 'nope' });
    const html = await res.text();
    expect(html).toContain('keep-me');
    expect(html).toContain('value="reader"');
    const action = /action="([^"]+)"/.exec(html)?.[1]?.replace(/&amp;/g, '&') ?? '';
    const retry = await post(action.split('?')[1] ?? '', { username: 'reader', password: PASSWORD, form_token: tokenOf(html) });
    expect(retry.status).toBe(303);
    expect(loc(retry).searchParams.get('state')).toBe('keep-me');
    expect(retry.headers.get('location')?.startsWith(OPEN_CB)).toBe(true);
  });

  it('cancel returns access_denied with the state and issues no code', async () => {
    const { post, app } = await boot();
    const res = await post(query({ redirect_uri: OPEN_CB, state: 's9' }), { cancel: '1' });
    expect(res.status).toBe(303);
    const to = loc(res);
    expect(`${to.protocol}//${to.host}${to.pathname}`).toBe(OPEN_CB);
    expect(to.searchParams.get('error')).toBe('access_denied');
    expect(to.searchParams.get('state')).toBe('s9');
    expect(app.service.store.state.authorizationCodes).toEqual([]);
  });

  it('re-validates every parameter on POST (no redirect for untrusted addresses)', async () => {
    const { get, post, tokenOf } = await boot();
    const good = query();
    const token = tokenOf(await (await get(good)).text());
    const creds = { username: 'reader', password: PASSWORD, form_token: token };
    for (const over of [{ redirect_uri: `${STORE_CB}/x` }, { client_id: 'nobody' }, { redirect_uri: null }] satisfies Req[]) {
      const res = await post(query(over), creds);
      expect(res.status).toBe(400);
      expect(res.headers.get('location')).toBeNull();
    }
    const bad = await post(query({ code_challenge_method: 'plain' }), creds);
    expect(bad.status).toBe(303);
    expect(loc(bad).searchParams.get('error')).toBe('invalid_request');
    expect(loc(bad).searchParams.get('code')).toBeNull();
  });

  describe('form token', () => {
    const creds = { username: 'reader', password: PASSWORD };
    it('is required', async () => {
      const { post, app } = await boot();
      for (const form of [creds, { ...creds, form_token: '' }]) {
        const res = await post(query(), form);
        expect(res.status).toBe(400);
        expect(res.headers.get('location')).toBeNull();
        expect(await res.text()).toContain('expired or is not valid');
      }
      expect(app.service.store.state.authorizationCodes).toEqual([]);
    });

    it('is refused when altered', async () => {
      const { get, post, tokenOf, app } = await boot();
      const token = tokenOf(await (await get(query())).text());
      const flipped = token.slice(0, -1) + (token.endsWith('A') ? 'B' : 'A');
      for (const t of [flipped, token + 'x', token.replace('v1.', 'v2.'), token.replace(/\.\d+\./, '.99999999999999.')]) {
        const res = await post(query(), { ...creds, form_token: t });
        expect(res.status).toBe(400);
      }
      expect(app.service.store.state.authorizationCodes).toEqual([]);
    });

    it('expires', async () => {
      const { get, post, tokenOf, tick } = await boot();
      const token = tokenOf(await (await get(query())).text());
      tick(10 * 60 * 1000 - 1);
      expect((await post(query(), { ...creds, form_token: token })).status).toBe(303);
      tick(2);
      expect((await post(query(), { ...creds, form_token: token })).status).toBe(400);
    });

    it.each([
      ['state', { state: 'other-state' }],
      ['code challenge', { code_challenge: challengeOf('another') }],
      ['redirect address', { redirect_uri: OPEN_CB }],
    ] satisfies [string, Req][])('does not work with a different %s', async (_n, over) => {
      const { get, post, tokenOf, app } = await boot();
      const token = tokenOf(await (await get(query())).text());
      const res = await post(query(over), { ...creds, form_token: token });
      expect(res.status).toBe(400);
      expect(res.headers.get('location')).toBeNull();
      expect(app.service.store.state.authorizationCodes).toEqual([]);
    });

    it('is not accepted from another server instance (per-process secret)', async () => {
      const a = new FormTokens(randomBytes(32));
      const b = new FormTokens(randomBytes(32));
      const p = { clientId: CLIENT, redirectUri: STORE_CB, state: 's', codeChallenge: 'c'.repeat(43), codeChallengeMethod: 'S256' };
      const t = a.issue(1000, p);
      expect(a.verify(t, 1000, p)).toBe(true);
      expect(b.verify(t, 1000, p)).toBe(false);
    });
  });

  it('refuses a body that is not a form', async () => {
    const { url } = await boot();
    const res = await fetch(`${url}/oauth/authorize?${query()}`, { method: 'POST', headers: { 'content-type': 'application/json' }, body: '{}' });
    expect(res.status).toBe(415);
  });

  it('refuses duplicated credential fields', async () => {
    const { url, get, tokenOf } = await boot();
    const token = tokenOf(await (await get(query())).text());
    const body = `username=nobody&username=reader&password=${PASSWORD}&form_token=${token}`;
    const res = await fetch(`${url}/oauth/authorize?${query()}`, {
      method: 'POST',
      redirect: 'manual',
      headers: { 'content-type': 'application/x-www-form-urlencoded' },
      body,
    });
    expect(res.status).toBe(200);
    expect(res.headers.get('location')).toBeNull();
  });

  it('never logs passwords, codes or query strings', async () => {
    const lines: string[] = [];
    const { url } = await start({ log: (l) => lines.push(l) });
    const q = query();
    const page = await fetch(`${url}/oauth/authorize?${q}`);
    const token = /name="form_token" value="([^"]*)"/.exec(await page.text())?.[1] ?? '';
    const res = await fetch(`${url}/oauth/authorize?${q}`, {
      method: 'POST',
      redirect: 'manual',
      headers: { 'content-type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams({ username: 'reader', password: PASSWORD, form_token: token }),
    });
    const code = new URL(res.headers.get('location') ?? '').searchParams.get('code') ?? 'none';
    const log = lines.join('\n');
    expect(log).toContain('POST /oauth/authorize 303');
    for (const secret of [PASSWORD, code, token, 'st-1', 'code_challenge']) expect(log).not.toContain(secret);
  });

  it('reset clears issued codes', async () => {
    const { signIn, app } = await boot();
    await signIn();
    expect(app.service.store.state.authorizationCodes).toHaveLength(1);
    app.reset();
    expect(app.service.store.state.authorizationCodes).toEqual([]);
  });
});

describe('sign-in page markup', () => {
  async function page(): Promise<{ html: string; res: Response }> {
    const { get } = await boot();
    const res = await get(query());
    return { res, html: await res.text() };
  }
  const tag = (html: string, re: RegExp): string => re.exec(html)?.[0] ?? '';

  it('has lang, a title, labels, autocomplete and input types', async () => {
    const { html } = await page();
    expect(html).toMatch(/^<!doctype html>\n<html lang="en">/);
    expect(html).toMatch(/<title>[^<]+<\/title>/);
    expect(html).toMatch(/<h1>/);
    const user = tag(html, /<input\b[^>]*id="username"[^>]*>/);
    const pass = tag(html, /<input\b[^>]*id="password"[^>]*>/);
    expect(user).toContain('type="text"');
    expect(user).toContain('autocomplete="username"');
    expect(user).toContain('autocapitalize="none"');
    expect(pass).toContain('type="password"');
    expect(pass).toContain('autocomplete="current-password"');
    expect(html).toMatch(/<label for="username">Username<\/label>/);
    expect(html).toMatch(/<label for="password">Password<\/label>/);
    expect(html).toMatch(/<button class="button primary" type="submit">Sign in<\/button>/);
    expect(html).toMatch(/name="cancel"[^>]*formnovalidate/);
    expect(html.indexOf('Sign in</button>')).toBeLessThan(html.indexOf('Cancel</button>'));
    expect(html).not.toContain('<script');
  });

  it('ties the error to the fields with aria-describedby and announces it', async () => {
    const { signIn } = await boot();
    const html = await (await signIn({}, { username: 'reader', password: 'nope' })).text();
    expect(html).toMatch(/<p id="form-error" class="alert" role="alert">/);
    for (const id of ['username', 'password']) {
      const input = tag(html, new RegExp(`<input\\b[^>]*id="${id}"[^>]*>`));
      expect(input).toContain('aria-describedby="form-error"');
      expect(input).toContain('aria-invalid="true"');
    }
    const first = await page();
    expect(first.html).not.toContain('aria-describedby');
    expect(first.html).not.toContain('role="alert"');
  });

  it('marks itself as a test store', async () => {
    const { html } = await page();
    expect(html).toContain('<p class="badge">Test store</p>');
    expect(html).toContain('not a real store');
  });

  it('zooms: viewport allows scaling, text is relative, targets are at least 44 pt, focus is visible', async () => {
    const { html } = await page();
    const viewport = tag(html, /<meta name="viewport"[^>]*>/);
    expect(viewport).toBe('<meta name="viewport" content="width=device-width, initial-scale=1">');
    expect(viewport).not.toMatch(/user-scalable|maximum-scale|minimum-scale/);
    expect(PAGE_CSS).not.toMatch(/font-size\s*:\s*[\d.]+px/);
    const fontSizes = [...PAGE_CSS.matchAll(/font-size\s*:\s*([^;]+);/g)].map((m) => m[1]);
    for (const s of fontSizes) expect(s).toMatch(/^(\d+(\.\d+)?(rem|em|%))$/);
    const rule = (sel: string) => new RegExp(`${sel.replace('.', '\\.')}\\s*\\{([^}]*)\\}`).exec(PAGE_CSS)?.[1] ?? '';
    for (const sel of ['.input', '.button']) {
      const minHeight = /min-height:\s*([\d.]+)rem/.exec(rule(sel))?.[1];
      expect(Number(minHeight) * 16, sel).toBeGreaterThanOrEqual(44 * (4 / 3));
    }
    expect(PAGE_CSS).toMatch(/:focus-visible[^{]*\{[^}]*outline:\s*[\d.]+rem solid/);
    expect(PAGE_CSS).not.toMatch(/outline(-style)?:\s*(none|0)\s*[;}]/);
    // Reflow at 320 px: a fluid column, no fixed widths in px.
    expect(PAGE_CSS).toMatch(/main\s*\{[^}]*max-width:\s*28rem/);
    expect(PAGE_CSS).not.toMatch(/\bwidth:\s*\d+px/);
    expect(PAGE_CSS).toContain('overflow-wrap: anywhere');
  });

  it('has sufficient contrast in light and dark', async () => {
    const lum = (hex: string): number => {
      const c = [1, 3, 5].map((i) => parseInt(hex.slice(i, i + 2), 16) / 255).map((v) => (v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4));
      return 0.2126 * (c[0] as number) + 0.7152 * (c[1] as number) + 0.0722 * (c[2] as number);
    };
    const ratio = (a: string, b: string): number => {
      const [hi, lo] = [lum(a), lum(b)].sort((x, y) => y - x);
      return ((hi as number) + 0.05) / ((lo as number) + 0.05);
    };
    const vars = (block: string): Record<string, string> =>
      Object.fromEntries([...block.matchAll(/--([\w-]+):\s*(#[0-9a-f]{6})/gi)].map((m) => [m[1] as string, m[2] as string]));
    const darkBlock = /@media \(prefers-color-scheme: dark\) \{([\s\S]*?)\n\}/.exec(PAGE_CSS)?.[1] ?? '';
    expect(darkBlock).not.toBe('');
    const light = vars(PAGE_CSS.slice(0, PAGE_CSS.indexOf('@media')));
    const dark = { ...light, ...vars(darkBlock) };
    for (const [name, v] of [['light', light], ['dark', dark]] as const) {
      const pairs: [string, string, number][] = [
        ['text', 'bg', 4.5],
        ['muted', 'bg', 4.5],
        ['danger', 'danger-bg', 4.5],
        ['danger', 'bg', 4.5],
        ['on-accent', 'accent', 4.5],
        ['accent', 'bg', 4.5],
        ['badge-text', 'badge-bg', 4.5],
        ['border', 'bg', 3],
        ['focus', 'bg', 3],
        ['accent', 'bg', 3],
      ];
      for (const [fg, bg, min] of pairs) {
        expect(ratio(v[fg] as string, v[bg] as string), `${name} ${fg} on ${bg}`).toBeGreaterThanOrEqual(min);
      }
    }
  });

  it('references no external resource', async () => {
    const { html } = await page();
    expect(html).not.toMatch(/\b(src|srcset|poster|data)\s*=/i);
    expect(html).not.toMatch(/<(link|script|img|iframe|object|embed|video|audio|source)\b/i);
    expect(html).not.toMatch(/url\(|@import|@font-face/i);
    expect(PAGE_CSS).not.toMatch(/url\(|@import|@font-face/i);
    expect(html).not.toMatch(/https?:\/\//i);
    // The only URL in the page is the same-origin form action.
    expect([...html.matchAll(/\b(href|action)\s*=\s*"([^"]*)"/gi)].map((m) => m[1])).toEqual(['action']);
    expect(/action="(\/oauth\/authorize\?[^"]*)"/.test(html)).toBe(true);
  });
});

describe('security headers', () => {
  it('sends the policy on the sign-in page, its error render and the untrusted-request error page', async () => {
    const { get, signIn } = await boot();
    const responses = [await get(query()), await signIn({}, { username: 'reader', password: 'x' }), await get(query({ client_id: 'nobody' }))];
    for (const res of responses) {
      const csp = res.headers.get('content-security-policy') ?? '';
      expect(csp).toMatch(/default-src 'none'/);
      expect(csp).toMatch(/style-src 'nonce-[A-Za-z0-9+/=]{20,}'/);
      expect(csp).toContain("frame-ancestors 'none'");
      expect(csp).toContain("base-uri 'none'");
      expect(csp).not.toMatch(/unsafe-|\*/);
      expect(res.headers.get('x-frame-options')).toBe('DENY');
      expect(res.headers.get('referrer-policy')).toBe('no-referrer');
      expect(res.headers.get('cache-control')).toBe('no-store');
      expect(res.headers.get('x-content-type-options')).toBe('nosniff');
      const nonce = /nonce-([^']+)'/.exec(csp)?.[1] ?? '';
      expect(await res.text()).toContain(`<style nonce="${nonce}">`);
    }
  });

  it('allows form posts to self and the registered callback schemes only (so the redirect is not blocked)', async () => {
    const { get } = await boot();
    const csp = (await get(query())).headers.get('content-security-policy') ?? '';
    expect(csp).toContain("form-action 'self' golpo-plugin: golpo-open-plugin:");
    const err = (await get(query({ redirect_uri: 'https://evil.example/' }))).headers.get('content-security-policy') ?? '';
    expect(err).toContain("form-action 'none'");
  });

  it('uses a fresh nonce for every response', async () => {
    const { get } = await boot();
    const a = (await get(query())).headers.get('content-security-policy');
    const b = (await get(query())).headers.get('content-security-policy');
    expect(a).not.toBe(b);
  });
});

describe('escapeHtml', () => {
  it('escapes markup and quote characters', () => {
    expect(escapeHtml(`<script>alert("x")</script> & 'y' \`z\``)).toBe(
      '&lt;script&gt;alert(&quot;x&quot;)&lt;/script&gt; &amp; &#39;y&#39; &#96;z&#96;',
    );
    expect(escapeHtml('a\u0000b\u001fc\td\ne')).toBe('a�b�c\td\ne');
    expect(escapeHtml('already &amp; escaped')).toBe('already &amp;amp; escaped');
    expect(escapeHtml('plain text 123')).toBe('plain text 123');
  });

  it('keeps hostile request parameters from breaking out of the page', async () => {
    const { get } = await boot();
    const state = `"><img src=x onerror=alert(1)>'`;
    const html = await (await get(query({ state }))).text();
    expect(html).not.toContain('<img');
    expect(html).not.toContain(`"><`);
    const action = /action="([^"]*)"/.exec(html)?.[1] ?? '';
    expect(action).not.toMatch(/[<>"' ]/);
  });
});
