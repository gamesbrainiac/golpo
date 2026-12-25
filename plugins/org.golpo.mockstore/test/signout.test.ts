// signOut of the mock store plugin (REF-511), run in the SDK's MockHost with the recorded fixtures (signout.json,
// account.json, refresh.json): no network. Synthetic inline fixtures (not in the recorded files): a revoke the store
// answers 400, 401, 429 and 503, and a revoke for the refresh token of the interleaving test.
import { readdirSync, readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeAll, describe, expect, it } from 'vitest';
import { bundlePlugin, type Fixture, type HarnessEngine, MockClock, MockHost, parseFixtureFile, PluginFault } from '@golpoaudio/plugin-sdk';
import { STORAGE_KEYS } from '../src/keys.js';

const DIR = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const MANIFEST = JSON.parse(readFileSync(join(DIR, 'manifest.json'), 'utf8'));
const FIXTURES = join(DIR, 'fixtures');
const STORE = 'https://mock-store.golpo.test';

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

const recorded = (): Fixture[] =>
  readdirSync(FIXTURES)
    .filter((f) => f.endsWith('.json'))
    .flatMap((f) => parseFixtureFile(readFileSync(join(FIXTURES, f), 'utf8'), f));

const revokeForm = (token: string) => ({ form: [['token', token], ['client_id', 'org.golpo.mockstore']] });
function revokeAnswer(token: string, answer: object): Fixture[] {
  return parseFixtureFile(
    JSON.stringify({ format: 1, fixtures: [{ request: { method: 'POST', url: STORE + '/oauth/revoke', body: revokeForm(token) }, ...answer }] }),
    'inline',
  );
}
const status = (code: number, headers: Record<string, string> = {}) => ({ response: { status: code, headers } });

async function start(access: string | null, refresh: string | null, extra: Fixture[] = [], expiresIn = 600_000) {
  const clock = new MockClock();
  const host = new MockHost({ manifest: MANIFEST, clock, fixtures: [...recorded(), ...extra] });
  const seed: Record<string, string> = {};
  if (access !== null) seed[STORAGE_KEYS.accessToken] = access;
  if (refresh !== null) seed[STORAGE_KEYS.refreshToken] = refresh;
  if (access !== null) seed[STORAGE_KEYS.accessExpiresAt] = String(clock.now() + expiresIn);
  host.secureStorage!.seed(seed);
  const engine = await host.load(bundle, { entryPoints: ['signOut', 'getAccount'] });
  open.push(engine);
  const requests = () => host.fetch!.requests.map((r) => `${r.method} ${r.url.replace(STORE, '')}`);
  return { host, clock, engine, requests };
}

const stored = (t: { host: MockHost }) => t.host.secureStorage!.snapshot();
const noSecrets = (t: { host: MockHost }) => expect(Object.keys(stored(t))).toEqual([]);

describe('signed in and online', () => {
  it('revokes the refresh token at the store, removes every token, and getAccount then reports signed out with no request', async () => {
    const t = await start('access-signout', 'refresh-signout');
    await t.engine.call('signOut', []);
    const revokes = t.host.fetch!.requests.filter((r) => r.url.endsWith('/oauth/revoke'));
    expect(revokes).toHaveLength(1);
    expect(revokes[0]!.method).toBe('POST');
    expect(String(revokes[0]!.body)).toBe('token=refresh-signout&client_id=org.golpo.mockstore');
    noSecrets(t);
    expect(await t.engine.call('getAccount', [])).toEqual({ signedIn: false });
    expect(t.requests()).toEqual(['POST /oauth/revoke']);
  });

  it('revokes before it removes anything', async () => {
    const t = await start('access-signout', 'refresh-signout');
    await t.engine.call('signOut', []);
    const calls = t.host.calls;
    const revoke = calls.findIndex((c) => c.member === 'fetch');
    const firstRemove = calls.findIndex((c) => c.member === 'secureStorage.remove');
    expect(revoke).toBeGreaterThanOrEqual(0);
    expect(firstRemove).toBeGreaterThan(revoke);
  });
});

describe('offline path', () => {
  it('still removes every token and resolves when the revoke cannot reach the store', async () => {
    const t = await start('access-signout-offline', 'refresh-signout-offline');
    await expect(t.engine.call('signOut', [])).resolves.toBeUndefined();
    expect(t.requests()).toEqual(['POST /oauth/revoke']);
    expect(t.host.calls.find((c) => c.member === 'fetch')?.ok).toBe(false);
    noSecrets(t);
    expect(await t.engine.call('getAccount', [])).toEqual({ signedIn: false });
  });

  it.each([
    ['429', 429],
    ['503', 503],
  ])('treats a store that answers %s to the revoke as unreachable: tokens removed, resolves', async (_n, code) => {
    const t = await start('access-x', 'refresh-x', revokeAnswer('refresh-x', status(code, { 'retry-after': '30' })));
    await expect(t.engine.call('signOut', [])).resolves.toBeUndefined();
    noSecrets(t);
  });
});

describe('a store that rejects the revoke', () => {
  it.each([400, 401])('answer %i (already revoked) is not an error: tokens removed, resolves', async (code) => {
    const t = await start('access-x', 'refresh-x', revokeAnswer('refresh-x', status(code)));
    await expect(t.engine.call('signOut', [])).resolves.toBeUndefined();
    noSecrets(t);
    expect(t.requests()).toEqual(['POST /oauth/revoke']);
  });

  it('a refresh token revoked earlier is answered invalid_grant by the store, and the plugin holds nothing afterwards', async () => {
    const t = await start('access-signout-revoked', 'refresh-signout-revoked');
    await t.engine.call('signOut', []);
    noSecrets(t);
    const answer = await t.host.fetch!.fetch([
      STORE + '/oauth/token',
      {
        method: 'POST',
        headers: { 'content-type': 'application/x-www-form-urlencoded' },
        body: 'grant_type=refresh_token&refresh_token=refresh-signout-revoked&client_id=org.golpo.mockstore',
      },
    ]);
    expect(answer['status']).toBe(400);
    expect(String(answer['body'])).toContain('invalid_grant');
  });
});

describe('already signed out', () => {
  it('completes with no request', async () => {
    const t = await start(null, null);
    await expect(t.engine.call('signOut', [])).resolves.toBeUndefined();
    expect(t.requests()).toEqual([]);
  });

  it('a second sign-out sends nothing', async () => {
    const t = await start('access-signout', 'refresh-signout');
    await t.engine.call('signOut', []);
    await t.engine.call('signOut', []);
    expect(t.requests()).toEqual(['POST /oauth/revoke']);
  });
});

describe('a refresh in flight', () => {
  // The harness engine runs one entry-point call at a time, so the interleaving is driven on the modules directly
  // with a scripted `host` (a Map for secure storage and a fetch the test holds): the token manager's single-flight
  // state and sign-out's `endSession` are the same module state a real runtime shares.
  async function interleave(release: 'after-signout' | 'during-writes') {
    const store = new Map<string, string>([
      [STORAGE_KEYS.accessToken, 'access-old'],
      [STORAGE_KEYS.refreshToken, 'refresh-old'],
      [STORAGE_KEYS.accessExpiresAt, '1'], // expired: the next authorised call refreshes
    ]);
    const sets: string[] = [];
    let releaseToken!: () => void;
    const tokenGate = new Promise<void>((r) => (releaseToken = r));
    let tokenSent!: () => void;
    const tokenArrived = new Promise<void>((r) => (tokenSent = r));
    const urls: string[] = [];
    let signOutPromise: Promise<void> = Promise.resolve();
    let signOut!: () => Promise<void>;
    class PluginError extends Error {
      constructor(
        readonly code: string,
        message: string,
      ) {
        super(message);
      }
    }
    (globalThis as { host?: unknown }).host = {
      PluginError,
      secureStorage: {
        get: async (k: string) => store.get(k) ?? null,
        set: async (k: string, v: string) => {
          sets.push(k);
          store.set(k, v);
          if (release === 'during-writes' && k === STORAGE_KEYS.refreshToken) {
            signOutPromise = signOut(); // sign-out starts between the writes and runs while this refresh is still persisting
            await new Promise((r) => setTimeout(r, 20));
          }
        },
        remove: async (k: string) => void store.delete(k),
      },
      fetch: async (url: string) => {
        urls.push(url);
        if (url.endsWith('/oauth/token')) {
          tokenSent();
          if (release === 'after-signout') await tokenGate;
          return { status: 200, headers: {}, body: { access_token: 'access-new', refresh_token: 'refresh-new', expires_in: 900 } };
        }
        return { status: 200, headers: {}, body: null };
      },
    };
    const { authorisedFetch } = await import('../src/tokens.js');
    signOut = (await import('../src/signout.js')).signOut;
    const call = authorisedFetch(STORE + '/v1/account').then(
      () => 'resolved',
      (e: unknown) => (e as { code?: string }).code ?? 'other',
    );
    await tokenArrived;
    if (release === 'after-signout') {
      signOutPromise = signOut();
      await new Promise((r) => setTimeout(r, 20)); // sign-out revokes and wipes while the refresh answer is held
      releaseToken();
      await signOutPromise;
    }
    const outcome = await call;
    await signOutPromise;
    return { store, sets, urls, outcome };
  }

  it('cannot write tokens back after sign-out: the held refresh answer arrives after the wipe and writes nothing', async () => {
    const r = await interleave('after-signout');
    expect(r.outcome).toBe('auth-required');
    expect(r.sets).toEqual([]);
    expect([...r.store.keys()]).toEqual([]);
    expect(r.urls.filter((u) => u.endsWith('/oauth/revoke'))).toHaveLength(1);
  });

  it('removes what a refresh wrote while sign-out was running', async () => {
    const r = await interleave('during-writes');
    expect(r.outcome).toBe('auth-required');
    expect([...r.store.keys()]).toEqual([]);
  });
});

describe('no token leaks', () => {
  it('no log entry and no error message holds a token, online, offline or rejected', async () => {
    const cases: [string, Fixture[]][] = [
      ['refresh-signout', []],
      ['refresh-signout-offline', []],
      ['refresh-rej', revokeAnswer('refresh-rej', status(401))],
    ];
    for (const [refresh, extra] of cases) {
      const t = await start('access-' + refresh, refresh, extra);
      await t.engine.call('signOut', []);
      const text = t.host.log.lines().join('\n');
      expect(text).not.toContain(refresh);
      expect(text).not.toContain('access-' + refresh);
    }
  });
});
