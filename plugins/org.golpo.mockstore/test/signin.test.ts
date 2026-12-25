// signIn of the mock store plugin (REF-504), run in the SDK's MockHost with the recorded fixtures: no network.
import { readFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeAll, describe, expect, it } from 'vitest';
import { bundlePlugin, type HarnessEngine, HostCallRejection, MockHost, PluginFault } from '@golpoaudio/plugin-sdk';
import { STORAGE_KEYS } from '../src/keys.js';
import { base64url, queryParam } from '../src/signin.js';

const DIR = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const MANIFEST = JSON.parse(readFileSync(join(DIR, 'manifest.json'), 'utf8'));
const CALLBACK = 'golpo-plugin://callback/org.golpo.mockstore';

let bundle: string;
beforeAll(async () => {
  const built = await bundlePlugin({ projectDir: DIR, entry: join(DIR, 'src/index.ts') });
  expect(built.problems).toEqual([]);
  bundle = built.code ?? '';
});

const open: HarnessEngine[] = [];
afterEach(async () => {
  for (const engine of open.splice(0)) await engine.dispose();
});

type Thrown = { code?: string; reason?: string; message: string };
type Sheet = (url: URL) => string | HostCallRejection;

async function signIn(sheet: Sheet, seed = 1) {
  const sheets: URL[] = [];
  let n = seed;
  const host = new MockHost({
    manifest: MANIFEST,
    fixturesDir: join(DIR, 'fixtures'),
    randomBytes: (length: number) => Uint8Array.from({ length }, () => (n = (n * 31 + 7) % 251)),
    openSignIn: (args: unknown[]) => {
      const url = new URL((args[0] as { url: string }).url);
      sheets.push(url);
      const answer = sheet(url);
      if (answer instanceof HostCallRejection) throw answer;
      return { callbackUrl: answer, cookies: [] };
    },
  } as never);
  const engine = await host.load(bundle, { entryPoints: ['signIn'] });
  open.push(engine);
  try {
    return { result: await engine.call('signIn', []), host, sheets };
  } catch (error) {
    // What the plugin threw (code, reason, message) is in `thrown`; a host.PluginError reaches the harness as a fault.
    if (error instanceof PluginFault) return { fault: { ...(error.thrown ?? {}), message: (error.thrown as { message?: string } | undefined)?.message ?? error.detail } as Thrown, host, sheets };
    throw error;
  }
}

const complete = (code: string): Sheet => (url) =>
  `${url.searchParams.get('redirect_uri')}?code=${encodeURIComponent(code)}&state=${encodeURIComponent(url.searchParams.get('state') ?? '')}`;

describe('signIn', () => {
  it('opens the store page with PKCE S256, exchanges the code and stores the tokens only in secure storage', async () => {
    const { result, fault, host, sheets } = await signIn(complete('code-signin'));
    expect(fault).toBeUndefined();
    expect(result ?? null).toBeNull();
    const params = Object.fromEntries(sheets[0]!.searchParams);
    expect(sheets[0]!.origin + sheets[0]!.pathname).toBe('https://mock-store.golpo.test/oauth/authorize');
    expect(params).toMatchObject({ response_type: 'code', client_id: 'org.golpo.mockstore', redirect_uri: CALLBACK, code_challenge_method: 'S256' });
    expect(params.state).toMatch(/^[A-Za-z0-9_-]{22}$/);
    expect(params.code_challenge).toMatch(/^[A-Za-z0-9_-]{43}$/);
    const exchange = host.fetch.requests.filter((r) => r.url.endsWith('/oauth/token'));
    expect(exchange).toHaveLength(1);
    const form = Object.fromEntries(new URLSearchParams(exchange[0]!.body as string));
    expect(form).toMatchObject({ grant_type: 'authorization_code', code: 'code-signin', redirect_uri: CALLBACK, client_id: 'org.golpo.mockstore' });
    expect(form.code_verifier).toMatch(/^[A-Za-z0-9_-]{43}$/);
    expect(createHash('sha256').update(form.code_verifier!).digest('base64url')).toBe(params.code_challenge);
    const stored = host.secureStorage.snapshot();
    expect(stored[STORAGE_KEYS.accessToken]).toBe('access-signin');
    expect(stored[STORAGE_KEYS.refreshToken]).toBe('refresh-signin');
    expect(Number(stored[STORAGE_KEYS.accessExpiresAt])).toBeGreaterThan(0);
    const elsewhere = JSON.stringify([host.storage.snapshot(), host.settings.all(), sheets.map(String)]);
    expect(elsewhere).not.toMatch(/access-signin|refresh-signin/);
  });

  it('is auth-required reason cancelled when the sheet is closed, and stores nothing', async () => {
    const { fault, host } = await signIn(() => new HostCallRejection({ code: 'auth-required', reason: 'cancelled', message: 'closed' }));
    expect(fault?.code).toBe('auth-required');
    expect(fault?.reason).toBe('cancelled');
    expect(host.secureStorage.snapshot()).toEqual({});
    expect(host.fetch.requests).toHaveLength(0);
  });

  it('treats an access_denied callback as cancelled', async () => {
    const { fault, host } = await signIn((u) => `${u.searchParams.get('redirect_uri')}?error=access_denied&state=${u.searchParams.get('state')}`);
    expect(fault?.reason).toBe('cancelled');
    expect(host.secureStorage.snapshot()).toEqual({});
  });

  it('fails without a reason when the exchange is rejected, naming neither code nor tokens', async () => {
    const { fault, host } = await signIn(complete('code-exchange-rejected'));
    expect(fault?.code).toBe('auth-required');
    expect(fault?.reason).toBeUndefined();
    expect(fault?.message).toContain('invalid_grant');
    expect(fault?.message).not.toContain('code-exchange-rejected');
    expect(host.secureStorage.snapshot()).toEqual({});
  });

  it('fails on a state mismatch before any exchange', async () => {
    const { fault, host } = await signIn((u) => `${u.searchParams.get('redirect_uri')}?code=code-signin&state=other`);
    expect(fault?.code).toBe('auth-required');
    expect(fault?.reason).toBeUndefined();
    expect(host.fetch.requests).toHaveLength(0);
    expect(host.secureStorage.snapshot()).toEqual({});
  });

  it('draws a fresh verifier and state on every sign-in', async () => {
    const a = await signIn(complete('code-signin'), 1);
    const b = await signIn(complete('code-signin'), 2);
    expect(a.sheets[0]!.searchParams.get('code_challenge')).not.toBe(b.sheets[0]!.searchParams.get('code_challenge'));
    expect(a.sheets[0]!.searchParams.get('state')).not.toBe(b.sheets[0]!.searchParams.get('state'));
  });
});

describe('helpers', () => {
  it('converts standard base64 to base64url without padding', () => {
    expect(base64url('ab+/cd==')).toBe('ab-_cd');
  });
  it('reads query parameters and ignores the fragment', () => {
    expect(queryParam('x://c?a=1&state=s%20t+u#state=no', 'state')).toBe('s t u');
    expect(queryParam('x://c', 'a')).toBeNull();
  });
});
