// The store-to-host error mapping of the mock store plugin (REF-512): every entry point against every fault, run in the
// SDK's MockHost with fixtures only (no network).
//
// Fixtures: the faults are SYNTHETIC inline fixtures written here, in the recorder's format (the recorded 429, 503,
// timeout and offline answers of faults.json cover getAccount only; this table needs them for every URL). The late
// slot tests reuse the recorded files with one entry removed. A fault fixture carries no bearer pin, so it matches
// whatever token the plugin sends.
//
// "Slow store" and "offline" are the host's own: the sandbox has no timers, so `host.fetch` rejects with `network` and
// the host's reason (`timeout`, `offline`); the plugin lets it through unchanged and never retries.
import { readdirSync, readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeAll, describe, expect, it } from 'vitest';
import { bundlePlugin, type Fixture, type HarnessEngine, HostCallRejection, MockClock, MockHost, parseFixtureFile, PluginFault } from '@golpoaudio/plugin-sdk';
import { STORAGE_KEYS } from '../src/keys.js';

const DIR = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const MANIFEST = JSON.parse(readFileSync(join(DIR, 'manifest.json'), 'utf8'));
const FIXTURES = join(DIR, 'fixtures');
const STORE = 'https://mock-store.golpo.test';
const TOKEN = 'T1'.padEnd(22, 'A'); // a confirmation token as the host makes it
const ACCESS = 'access-fault-secret';
const REFRESH = 'refresh-fault-secret';
const ACCESS2 = 'access-fault-secret-2';
const REFRESH2 = 'refresh-fault-secret-2';
const SECRETS = [ACCESS, REFRESH, ACCESS2, REFRESH2, TOKEN, 'SECRETKEYSECRETKEY', 'SECRETSIG', 'code-fault', 'verifier'];
/** The most Retry-After the host honours (policy/limits.json maxPluginRetryAfterSeconds). */
const MAX_HINT = 3600;
/** Reasons only the host sets on `network`; the plugin sets none of its own. */
const HOST_NETWORK_REASONS = ['offline', 'timeout', 'invalid-json', 'protocol-error', 'connect-failed', 'dns-failed', 'tls-failed', 'aborted'];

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

const pathOf = (f: Fixture) => f.target.path.replace(/\/+$/, '');
const recorded = (): Fixture[] =>
  readdirSync(FIXTURES)
    .filter((f) => f.endsWith('.json'))
    .flatMap((f) => parseFixtureFile(readFileSync(join(FIXTURES, f), 'utf8'), f));

// ---------------------------------------------------------------- fixtures

type Answer = { response: { status: number; headers: Record<string, string>; body?: unknown } } | { failure: { reason: string } };
const reply = (status: number, body: unknown, headers: Record<string, string> = {}): Answer => ({
  response: { status, headers: { 'content-type': 'application/json', ...headers }, body: typeof body === 'string' ? body : { json: body } },
});
const failure = (reason: string): Answer => ({ failure: { reason } });

interface Slot {
  method: string;
  path: string; // with the query
  auth: boolean; // answered only to an authenticated request in the real store
  form?: [string, string][];
}
function fixturesFor(entries: { slot: Slot; answer: Answer }[]): Fixture[] {
  return parseFixtureFile(
    JSON.stringify({
      format: 1,
      fixtures: entries.map(({ slot, answer }) => ({
        request: { method: slot.method, url: STORE + slot.path, ...(slot.form !== undefined ? { body: { form: slot.form } } : {}) },
        ...answer,
      })),
    }),
    'inline',
  );
}
const refreshSlot = (token: string): Slot => ({ method: 'POST', path: '/oauth/token', auth: false, form: [['grant_type', 'refresh_token'], ['refresh_token', token], ['client_id', 'org.golpo.mockstore']] });
const NEW_PAIR = reply(200, { access_token: ACCESS2, refresh_token: REFRESH2, expires_in: 900 });

// ---------------------------------------------------------------- the entry points

interface EntryPoint {
  name: string;
  args: unknown[];
  /** Every request the entry point can send, in order. */
  slots: Slot[];
  signedIn: boolean;
}
const get = (path: string, auth: boolean): Slot => ({ method: 'GET', path, auth });
const ENTRIES: EntryPoint[] = [
  { name: 'getAccount', args: [], signedIn: true, slots: [get('/v1/account', true)] },
  { name: 'search', args: [{ text: '' }, null], signedIn: true, slots: [get('/v1/titles?marketplace=us', false), get('/v1/library', true)] },
  { name: 'getDetails', args: ['moby-dick'], signedIn: true, slots: [get('/v1/titles/moby-dick?marketplace=us', false), get('/v1/library', true), get('/v1/account', true)] },
  {
    name: 'acquire',
    args: ['moby-dick', 'credit', { confirmationToken: TOKEN }],
    signedIn: true,
    slots: [get('/v1/library/moby-dick', true), { method: 'POST', path: '/v1/purchases', auth: true }],
  },
  { name: 'getDownload', args: ['dracula'], signedIn: true, slots: [get('/v1/titles/dracula?marketplace=us', false), get('/v1/titles/dracula/licence?quality=high', true)] },
  { name: 'signIn', args: [], signedIn: false, slots: [{ method: 'POST', path: '/oauth/token', auth: false }] },
];

// ---------------------------------------------------------------- running one call

async function run(entry: EntryPoint, fixtures: Fixture[]) {
  const clock = new MockClock();
  const logs: unknown[] = [];
  const host = new MockHost({
    manifest: MANIFEST,
    clock,
    fixtures,
    onLog: (e: unknown) => logs.push(e),
    openSignIn: (args: unknown[]) => {
      const url = new URL((args[0] as { url: string }).url);
      return { callbackUrl: `${url.searchParams.get('redirect_uri')}?code=code-fault&state=${encodeURIComponent(url.searchParams.get('state') ?? '')}`, cookies: [] };
    },
  } as never);
  const seed: Record<string, string> = {};
  if (entry.signedIn) {
    seed[STORAGE_KEYS.accessToken] = ACCESS;
    seed[STORAGE_KEYS.refreshToken] = REFRESH;
    seed[STORAGE_KEYS.accessExpiresAt] = String(clock.now() + 600_000);
  }
  host.secureStorage!.seed(seed);
  const engine = await host.load(bundle, { entryPoints: [entry.name] });
  open.push(engine);
  let outcome: { result: unknown } | { fault: Fault };
  try {
    outcome = { result: await engine.call(entry.name, entry.args) };
  } catch (error) {
    if (!(error instanceof PluginFault)) throw error;
    const t = (error.thrown ?? {}) as { code?: string; reason?: string; message?: string; retryAfterSeconds?: number };
    outcome = {
      fault: { code: t.code, reason: t.reason, retryAfterSeconds: t.retryAfterSeconds, message: String(t.message ?? error.detail ?? ''), text: String(error) + JSON.stringify(error.thrown ?? {}) },
    };
  }
  const requests = host.fetch!.requests.map((r) => `${r.method} ${r.url.replace(STORE, '')}`);
  return { outcome, seed, storage: host.secureStorage!.snapshot(), requests, logs, local: JSON.stringify([host.storage!.snapshot(), host.settings!.all()]) };
}
interface Fault {
  code?: string;
  reason?: string;
  retryAfterSeconds?: number;
  message: string;
  text: string;
}
const faultOf = (r: { outcome: { result: unknown } | { fault: Fault } }): Fault => {
  if (!('fault' in r.outcome)) throw new Error('expected a rejection, resolved with ' + JSON.stringify(r.outcome.result));
  return r.outcome.fault;
};

/** The invariants of every failed call, whatever the fault. */
function invariants(r: Awaited<ReturnType<typeof run>>, f: Fault, entry: EntryPoint) {
  expect(f.code, 'never plugin-fault').not.toBe('plugin-fault');
  expect(['auth-required', 'not-entitled', 'rate-limited', 'network']).toContain(f.code);
  if (f.reason !== undefined) {
    // Only the plugin's own reasons, or the host's own network reasons passed through.
    const ok = (f.code === 'auth-required' && f.reason === 'cancelled') || (f.code === 'not-entitled' && f.reason === 'not-found') || (f.code === 'network' && HOST_NETWORK_REASONS.includes(f.reason));
    expect(ok, `reason ${f.reason} on ${f.code}`).toBe(true);
  }
  expect(f.message.length, 'the detail is in the message').toBeGreaterThan(0);
  for (const secret of SECRETS) {
    expect(f.message).not.toContain(secret);
    expect(f.text).not.toContain(secret);
    expect(JSON.stringify(r.logs)).not.toContain(secret);
    expect(r.local).not.toContain(secret);
  }
  // Bounded: no retry loop. One slot is at most hit twice (a 401 retry); the library pages are capped by the plugin.
  expect(r.requests.length, r.requests.join(', ')).toBeLessThanOrEqual(entry.slots.length * 2 + 2);
}

// ---------------------------------------------------------------- the table

interface Case {
  name: string;
  answer: Answer;
  /** Which slots the fault is put on. */
  on: (slot: Slot) => boolean;
  check: (f: Fault) => void;
}
const anySlot = () => true;
const rateLimited = (hint: number | undefined) => (f: Fault) => {
  expect(f.code).toBe('rate-limited');
  expect(f.reason).toBeUndefined();
  expect(f.retryAfterSeconds).toBe(hint);
  if (f.retryAfterSeconds !== undefined) {
    expect(Number.isInteger(f.retryAfterSeconds)).toBe(true);
    expect(f.retryAfterSeconds).toBeGreaterThanOrEqual(0);
    expect(f.retryAfterSeconds).toBeLessThanOrEqual(MAX_HINT);
  }
};
const networkNoReason = (f: Fault) => {
  expect(f.code).toBe('network');
  expect(f.reason).toBeUndefined();
};
const fromHost = (reason: string) => (f: Fault) => {
  expect(f.code).toBe('network');
  expect(f.reason).toBe(reason);
};

const CASES: Case[] = [
  { name: '429 with Retry-After 30', answer: reply(429, { error: 'rate-limited' }, { 'retry-after': '30' }), on: anySlot, check: rateLimited(30) },
  { name: '429 without Retry-After', answer: reply(429, { error: 'rate-limited' }), on: anySlot, check: rateLimited(undefined) },
  { name: '429 with Retry-After 0', answer: reply(429, {}, { 'retry-after': '0' }), on: anySlot, check: rateLimited(0) },
  { name: '429 with a fractional Retry-After rounds up', answer: reply(429, {}, { 'retry-after': '2.2' }), on: anySlot, check: rateLimited(3) },
  { name: '429 with a negative Retry-After', answer: reply(429, {}, { 'retry-after': '-5' }), on: anySlot, check: rateLimited(undefined) },
  { name: '429 with an unreadable Retry-After', answer: reply(429, {}, { 'retry-after': 'soon' }), on: anySlot, check: rateLimited(undefined) },
  { name: '429 with a Retry-After date', answer: reply(429, {}, { 'retry-after': 'Wed, 21 Oct 2026 07:28:00 GMT' }), on: anySlot, check: rateLimited(undefined) },
  { name: '429 with an empty Retry-After', answer: reply(429, {}, { 'retry-after': '' }), on: anySlot, check: rateLimited(undefined) },
  { name: '429 with an enormous Retry-After is clamped', answer: reply(429, {}, { 'retry-after': '99999999999' }), on: anySlot, check: rateLimited(MAX_HINT) },
  // A body that is not JSON is refused by the host itself (responseType json), before the plugin sees the status: the
  // call fails as the host made it, `network` with the host's reason `invalid-json`, whatever the status.
  { name: '429 with a non-JSON body (the host refuses it first)', answer: reply(429, '<html>slow down', { 'retry-after': '7' }), on: anySlot, check: fromHost('invalid-json') },
  { name: '500', answer: reply(500, { error: 'boom' }), on: anySlot, check: networkNoReason },
  { name: '502', answer: reply(502, { error: 'bad-gateway' }), on: anySlot, check: networkNoReason },
  { name: '502 with a non-JSON body (the host refuses it first)', answer: reply(502, 'bad gateway'), on: anySlot, check: fromHost('invalid-json') },
  { name: '503 with Retry-After', answer: reply(503, { error: 'service-unavailable' }, { 'retry-after': '30' }), on: anySlot, check: networkNoReason },
  { name: '200 with an unreadable body', answer: reply(200, '<html>not json'), on: anySlot, check: (f) => expect(f.code).toBe('network') },
  { name: '200 with an empty object', answer: reply(200, {}), on: anySlot, check: (f) => expect(['network', 'auth-required']).toContain(f.code) },
  { name: '200 with null', answer: reply(200, null), on: anySlot, check: (f) => expect(['network', 'auth-required']).toContain(f.code) },
  { name: '200 with an array', answer: reply(200, []), on: anySlot, check: (f) => expect(['network', 'auth-required']).toContain(f.code) },
  { name: '200 with a string', answer: reply(200, '"text"'), on: anySlot, check: (f) => expect(['network', 'auth-required']).toContain(f.code) },
  { name: '400 the entry point does not handle', answer: reply(400, { error: 'invalid-parameter' }), on: (s) => s.method === 'GET' && s.path.startsWith('/v1/'), check: networkNoReason },
  { name: 'timeout (slow store, as the host reports it)', answer: failure('timeout'), on: anySlot, check: fromHost('timeout') },
  { name: 'offline (as the host reports it)', answer: failure('offline'), on: anySlot, check: fromHost('offline') },
];

describe('every entry point against every fault', () => {
  for (const entry of ENTRIES) {
    describe(entry.name, () => {
      for (const c of CASES) {
        if (entry.name === 'signIn' && c.name.startsWith('400')) continue; // a refused exchange is auth-required by design
        // acquire reads no body of a 200 or 201: the status says the purchase (or the ownership) is real, so it resolves owned.
        if (entry.name === 'acquire' && /^200 with (an empty|null|an array|a string)/.test(c.name)) continue;
        it(c.name, async () => {
          const faulted = entry.slots.filter(c.on);
          if (faulted.length === 0) return;
          const r = await run(entry, fixturesFor(faulted.map((slot) => ({ slot, answer: c.answer }))));
          const f = faultOf(r);
          c.check(f);
          invariants(r, f, entry);
          // The first faulted request is the only one sent: no retry of a failure.
          expect(r.requests.length, r.requests.join(', ')).toBeLessThanOrEqual(entry.slots.length);
          expect(new Set(r.requests).size).toBe(r.requests.length);
          // A failed call writes nothing to secure storage.
          expect(r.storage).toEqual(r.seed);
        });
      }
    });
  }
});

describe('a 401 that survives the one refresh retry', () => {
  for (const entry of ENTRIES.filter((e) => e.signedIn)) {
    it(entry.name + ': auth-required, one refresh, one resend', async () => {
      const authSlots = entry.slots.filter((s) => s.auth);
      const fixtures = fixturesFor([
        ...authSlots.map((slot) => ({ slot, answer: reply(401, { error: 'invalid_token' }, { 'www-authenticate': 'Bearer error="invalid_token"' }) })),
        { slot: refreshSlot(REFRESH), answer: NEW_PAIR },
      ]);
      // The public requests are answered by the recorded fixtures; the authenticated ones are all faulted.
      const authPaths = authSlots.map((s) => s.path.split('?')[0]);
      const keep = recorded().filter((f) => !authPaths.includes(pathOf(f)) && !(pathOf(f) === '/oauth/token'));
      const r = await run(entry, [...keep, ...fixtures]);
      const f = faultOf(r);
      expect(f.code).toBe('auth-required');
      expect(f.reason).toBeUndefined();
      invariants(r, f, entry);
      expect(r.requests.filter((u) => u === 'POST /oauth/token')).toHaveLength(1);
      // The rotated pair of the one refresh is kept (the store spent the old refresh token); nothing else is written.
      expect(Object.keys(r.storage).sort()).toEqual(Object.values(STORAGE_KEYS).sort());
      expect(r.storage[STORAGE_KEYS.refreshToken]).toBe(REFRESH2);
      for (const slot of authSlots) expect(r.requests.filter((u) => u === `${slot.method} ${slot.path}`).length).toBeLessThanOrEqual(2);
    });
  }
});

describe('a refresh that fails', () => {
  const entry = ENTRIES[0]!;
  const expired = (n: number) => n; // the token is rejected by the first request, so the refresh is what fails
  void expired;
  const with401 = (answer: Answer) => run(entry, fixturesFor([{ slot: entry.slots[0]!, answer: reply(401, {}) }, { slot: refreshSlot(REFRESH), answer }]));

  it('rejected (400): auth-required and the three keys are wiped', async () => {
    const r = await with401(reply(400, { error: 'invalid_grant' }));
    expect(faultOf(r).code).toBe('auth-required');
    expect(faultOf(r).reason).toBeUndefined();
    expect(r.storage).toEqual({});
    invariants(r, faultOf(r), entry);
  });
  it.each([
    ['429 with Retry-After 12', reply(429, {}, { 'retry-after': '12' }), rateLimited(12)],
    ['429 without Retry-After', reply(429, {}), rateLimited(undefined)],
    ['429 with an enormous Retry-After', reply(429, {}, { 'retry-after': '1e9' }), rateLimited(undefined)],
    ['503', reply(503, {}), networkNoReason],
    ['timeout', failure('timeout'), fromHost('timeout')],
    ['offline', failure('offline'), fromHost('offline')],
  ] as [string, Answer, (f: Fault) => void][])('%s: mapped as everywhere else and the tokens stay', async (_n, answer, check) => {
    const r = await with401(answer);
    check(faultOf(r));
    invariants(r, faultOf(r), entry);
    expect(r.storage).toEqual(r.seed);
  });
  it('unusable tokens in a 200: auth-required and the keys are wiped', async () => {
    const r = await with401(reply(200, { access_token: ACCESS2 }));
    expect(faultOf(r).code).toBe('auth-required');
    expect(r.storage).toEqual({});
    invariants(r, faultOf(r), entry);
  });
});

describe('a late slot fails after an earlier request succeeded', () => {
  const without = (all: Fixture[], drop: (f: Fixture) => boolean) => all.filter((f) => !drop(f));

  it('getDetails: the library request of a signed-in user answered 429', async () => {
    const entry = ENTRIES[2]!;
    const base = without(recorded(), (f) => pathOf(f) === '/v1/library');
    const clock = new MockClock();
    const host = new MockHost({
      manifest: MANIFEST,
      clock,
      fixtures: [...base, ...fixturesFor([{ slot: get('/v1/library', true), answer: reply(429, {}, { 'retry-after': '9' }) }])],
    });
    host.secureStorage!.seed({ [STORAGE_KEYS.accessToken]: 'access-credit-offered', [STORAGE_KEYS.refreshToken]: 'refresh-credit-offered', [STORAGE_KEYS.accessExpiresAt]: String(clock.now() + 600_000) });
    const engine = await host.load(bundle, { entryPoints: ['getDetails'] });
    open.push(engine);
    const error = await engine.call('getDetails', entry.args).then(() => undefined, (e: unknown) => e);
    expect(error).toBeInstanceOf(PluginFault);
    const t = (error as PluginFault).thrown as { code?: string; retryAfterSeconds?: number };
    expect([t.code, t.retryAfterSeconds]).toEqual(['rate-limited', 9]);
    expect(Object.keys(host.secureStorage!.snapshot()).sort()).toEqual(Object.values(STORAGE_KEYS).sort());
  });

  it('acquire: a purchase that fails after the ownership check is network, never resent, key not in the message', async () => {
    const entry = ENTRIES[3]!;
    const run2 = async (answer: Answer) => {
      const clock = new MockClock();
      const host = new MockHost({
        manifest: MANIFEST,
        clock,
        fixtures: [...without(recorded(), (f) => f.request.method === 'POST' && pathOf(f) === '/v1/purchases'), ...fixturesFor([{ slot: { method: 'POST', path: '/v1/purchases', auth: true }, answer }])],
      });
      host.secureStorage!.seed({ [STORAGE_KEYS.accessToken]: 'access-buy', [STORAGE_KEYS.refreshToken]: 'refresh-buy', [STORAGE_KEYS.accessExpiresAt]: String(clock.now() + 600_000) });
      const engine = await host.load(bundle, { entryPoints: ['acquire'] });
      open.push(engine);
      const error = await engine.call('acquire', entry.args).then(() => undefined, (e: unknown) => e);
      expect(error).toBeInstanceOf(PluginFault);
      const t = (error as PluginFault).thrown as { code?: string; reason?: string; message?: string; retryAfterSeconds?: number };
      const purchases = host.fetch!.requests.filter((r) => r.method === 'POST' && r.url.endsWith('/v1/purchases'));
      expect(purchases).toHaveLength(1);
      expect(String(t.message) + String(error)).not.toContain(TOKEN);
      return t;
    };
    expect(await run2(failure('timeout'))).toMatchObject({ code: 'network', reason: 'timeout' });
    expect(await run2(failure('offline'))).toMatchObject({ code: 'network', reason: 'offline' });
    expect(await run2(reply(503, {}))).toMatchObject({ code: 'network' });
    expect(await run2(reply(429, {}, { 'retry-after': '30' }))).toMatchObject({ code: 'rate-limited', retryAfterSeconds: 30 });
  });
});

describe('no secret in a message about an unusable licence', () => {
  it('names fields only, never the key, an address with its signature or a token', async () => {
    const entry = ENTRIES[4]!;
    const licence = {
      scheme: 'aes-256-ctr',
      perFile: true,
      key: 'SECRETKEYSECRETKEY',
      expiresAt: '2030-01-01T00:00:00Z',
      files: [{ url: '/v1/downloads/x?sig=SECRETSIG', mimeType: 'audio/mpeg', iv: 'not-base64', sizeBytes: 5 }],
    };
    const r = await run(entry, fixturesFor([
      { slot: entry.slots[0]!, answer: reply(404, {}) },
      { slot: entry.slots[1]!, answer: reply(200, licence) },
    ]));
    const f = faultOf(r);
    expect(f.code).toBe('network');
    invariants(r, f, entry);
    expect(r.storage).toEqual(r.seed);
  });
});

describe('signOut', () => {
  it.each([
    ['429', reply(429, {}, { 'retry-after': '30' })],
    ['503', reply(503, {})],
    ['unreadable 200', reply(200, 'not json')],
    ['timeout', failure('timeout')],
    ['offline', failure('offline')],
  ] as [string, Answer][])('a revoke that fails (%s) is swallowed by design: resolves, tokens wiped, one request', async (_n, answer) => {
    const entry: EntryPoint = { name: 'signOut', args: [], signedIn: true, slots: [{ method: 'POST', path: '/oauth/revoke', auth: false }] };
    const r = await run(entry, fixturesFor([{ slot: entry.slots[0]!, answer }]));
    expect('result' in r.outcome).toBe(true);
    expect(r.storage).toEqual({});
    expect(r.requests).toEqual(['POST /oauth/revoke']);
  });
});

describe('a cancelled sign-in sheet', () => {
  it('is auth-required reason cancelled and sends nothing', async () => {
    const host = new MockHost({
      manifest: MANIFEST,
      fixtures: [],
      openSignIn: () => {
        throw new HostCallRejection({ code: 'auth-required', reason: 'cancelled', message: 'closed' });
      },
    } as never);
    const engine = await host.load(bundle, { entryPoints: ['signIn'] });
    open.push(engine);
    const error = await engine.call('signIn', []).then(() => undefined, (e: unknown) => e);
    expect(((error as PluginFault).thrown as { code?: string; reason?: string })).toMatchObject({ code: 'auth-required', reason: 'cancelled' });
    expect(host.fetch!.requests).toHaveLength(0);
    expect(host.secureStorage!.snapshot()).toEqual({});
  });
});
