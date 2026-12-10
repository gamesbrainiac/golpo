import { spawnSync } from 'node:child_process';
import { cpSync, existsSync, mkdirSync, readFileSync, symlinkSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import assert from 'node:assert/strict';
import { After, Before } from '@cucumber/cucumber';
import { hostAllowed, loadSdk } from './librivox.js';
import { requireCli, sdkDir, sdkImportName } from './sdk.js';

// Support for the @plugin-mock-store step definitions (task REF-501). They drive the reference
// "Audible-style" plugin org.golpo.mockstore through the plugin SDK's harness: the plugin is BUILT
// with `golpo-plugin build` (in a scratch copy, so the repository is never modified) and loaded in a
// MockHost made from its own manifest, with host.fetch answered from the plugin's recorded fixtures,
// host.auth.openSignIn answered by a scripted sign-in sheet, a fake secure storage that can be
// inspected, and a controllable clock. This is NOT the mock store SERVICE (tools/mock-store/, features
// in features/mock-store/): no request ever reaches it here, the fixtures are its recorded answers.
//
// Until the plugin exists (REF-502 scaffolds it, REF-503 records the fixtures, REF-504 to REF-513
// implement it) every step that needs it fails with "mock store plugin not found". Deferred scenarios
// never reach these steps (tools/bdd/tooling-skip.js); REF-516 removes the @wip tags (REF-515 for the
// two distribution scenarios).
//
// The contract this file assumes of the plugin (the implementing tasks may adjust it HERE, in this one
// file, when they make the scenarios pass; every provisional guess is in CASES, SESSIONS or WIRE):
//   plugins/org.golpo.mockstore/       manifest.json, src/ (entry src/index.ts), fixtures/
//   entry points                       search, getDetails, getDownload, signIn, signOut, getAccount, acquire
//                                      (globals of the bundle)
//   manifest                           capabilities account, search, source; permissions.network and
//                                      permissions.signIn both [mock-store.golpo.test]; secureStorage true;
//                                      settings marketplace (us, uk, de; default us) and quality (standard,
//                                      high; default high)
//   scenario selection                 a Before hook records the scenario's NAME; CASES (below) maps each
//                                      spec scenario name to the inputs the steps use, so the feature
//                                      files stay word for word the spec
//   sessions                           a scenario that needs a signed-in user signs in through the plugin's
//                                      own signIn: the scripted sheet returns `code=<SESSIONS code>` and the
//                                      recorded token exchange answers with that session's tokens. Every
//                                      session has its OWN token values, which is how the fixtures tell the
//                                      scenarios apart: a fixture pins `authorization: Bearer <access>` or
//                                      the form body `refresh_token=<refresh>` of its session.
//   clock                              the MockClock starts at 2026-01-01T00:00:00Z. The recorded token
//                                      response says expires_in 900; the recorded licence says expiresAt
//                                      2026-01-01T00:10:00Z (REF-503 normalises the recorded times to the
//                                      clock start, as a re-recording would otherwise carry real dates)
// Fixtures answer a request with the first unused matching entry and repeat the last one, so a case that
// needs two answers in a row (a 401, then the 200 after the refresh) lists them in order, or pins them
// by the session's token values.

const root = resolve(dirname(fileURLToPath(import.meta.url)), '../../..');
export const PLUGIN_ID = 'org.golpo.mockstore';
export const PLUGIN_DIR = join(root, 'plugins', PLUGIN_ID);
export const STORE_HOST = 'mock-store.golpo.test';
export const ALLOWED_HOSTS = [STORE_HOST];
export const ENTRY_POINTS = ['search', 'getDetails', 'getDownload', 'signIn', 'signOut', 'getAccount', 'acquire'];
export const CLIENT_ID = PLUGIN_ID;

/** Provisional wire paths of the store (the mock store's tools/test/support/mock-store.js `WIRE`). */
export const WIRE = {
  titles: '/v1/titles',
  token: '/oauth/token',
  revoke: '/oauth/revoke',
  account: '/v1/account',
  library: '/v1/library',
  purchases: '/v1/purchases',
  idempotencyHeader: 'idempotency-key',
};

/** Seed titles (tools/mock-store/seed/catalogue.json). */
export const TITLES = {
  /** Credit-eligible, on sale in the US marketplace only. */
  credit: 'moby-dick',
  /** The title the owned-title scenarios use (owned in their recorded library). */
  owned: 'dracula',
  /** Not credit-eligible. */
  notEligible: 'a-christmas-carol',
  /** On sale in the UK marketplace only. */
  ukOnly: 'through-the-looking-glass',
};

/** The titles the specification names with an illustrative id (`B001`) and the seed title standing in for each. */
export const TITLE_ALIASES = { B001: TITLES.credit };

/** Seconds an access token lives in the recorded token responses. */
export const ACCESS_TTL_SECONDS = 900;
/** Seconds the licence stays valid in the recorded licence responses. */
export const LICENCE_TTL_SECONDS = 600;

/**
 * The tokens of one scenario's signed-in session. Distinct values per session so fixtures can pin them
 * (a recorded fixture keeps the real shape and takes these values when REF-503 pins it).
 */
export function sessionOf(name) {
  return {
    name,
    code: `code-${name}`,
    access: `access-${name}`,
    refresh: `refresh-${name}`,
    access2: `access-${name}-2`,
    refresh2: `refresh-${name}-2`,
  };
}

/** A confirmation token as the host makes it: 22 base64url characters. */
export const confirmationToken = (n) => `T${n}`.padEnd(22, 'A');

const EXPIRED = (ACCESS_TTL_SECONDS + 60) * 1000;

/**
 * The inputs of each spec scenario, by scenario name (the feature files carry the spec's words only).
 *   session    the signed-in session established first (SESSIONS); absent: no tokens are stored
 *   entry,args the entry point called by the "When" step
 *   advanceMs  clock movement after sign-in and before the call
 *   settings   user setting values
 *   title,tokens   acquire inputs
 * The fixtures REF-503 records (or writes) must answer exactly these requests.
 */
export const CASES = {
  'Manifest validates': {},
  'Not in release builds': {},
  'Installed by link from the mock store': {},
  'Successful sign-in': { session: 'signin' },
  'User cancels': { session: 'cancelled' },
  'Unverified warning before the store page': { session: 'unverified' },
  'Code exchange rejected': { session: 'exchange-rejected' },
  'Expired access token refreshed': { session: 'refresh-ok', advanceMs: EXPIRED, entry: 'getAccount' },
  'Refresh token revoked': { session: 'refresh-revoked', advanceMs: EXPIRED, entry: 'getAccount' },
  // getDetails makes several authenticated requests at once (title, account, library): the single-flight case.
  'Concurrent calls refresh once': { session: 'refresh-burst', advanceMs: EXPIRED, entry: 'getDetails', args: [TITLES.credit] },
  'Signed-in summary': { session: 'summary', entry: 'getAccount', credits: 3, owned: 2 },
  'Signed out': { entry: 'getAccount' },
  'Mixed availability': { session: 'mixed', entry: 'search', args: [{ text: '' }, null] },
  'Signed-out search': { entry: 'search', args: [{ text: '' }, null] },
  'Marketplace respected': { settings: { marketplace: 'uk' }, entry: 'search', args: [{ text: '' }, null] },
  'Credit offered': { session: 'credit-offered', entry: 'getDetails', args: [TITLES.credit] },
  'Sample and size in details': { entry: 'getDetails', args: [TITLES.owned] },
  'No credits left': { session: 'no-credits', entry: 'getDetails', args: [TITLES.credit] },
  'Already owned': { session: 'already-owned', entry: 'getDetails', args: [TITLES.owned] },
  'Buy with a credit': { session: 'buy', title: TITLES.credit, tokens: [confirmationToken(1)] },
  'Insufficient credits': { session: 'insufficient', title: TITLES.credit, tokens: [confirmationToken(2)] },
  'Non-credit method': { title: TITLES.credit },
  'Missing token': { title: TITLES.credit },
  'Retry with a new token after network failure': { session: 'retry', title: TITLES.credit, tokens: [confirmationToken(3), confirmationToken(4)] },
  'Owned title descriptor': { session: 'download', entry: 'getDownload', args: [TITLES.owned] },
  'Not owned': { session: 'not-owned', entry: 'getDownload', args: [TITLES.credit] },
  'Key absent from logs': { session: 'key-logs', entry: 'getDownload', args: [TITLES.owned] },
  'Fresh URLs on resume': { session: 'resume', entry: 'getDownload', args: [TITLES.owned] },
  'Sign out online': { session: 'signout', entry: 'signOut' },
  'Sign out offline': { session: 'signout-offline', entry: 'signOut' },
  'Revoked tokens are unusable': { session: 'signout-revoked', entry: 'signOut' },
  'Rate limited': { session: 'rate-limited', entry: 'getAccount', retryAfterSeconds: 30 },
  'Server unavailable': { session: 'unavailable', entry: 'getAccount' },
  'Slow store': { session: 'slow', entry: 'getAccount' },
  Offline: { session: 'offline', entry: 'getAccount' },
  'Quality changes the licence request': { session: 'quality', entry: 'getDownload', args: [TITLES.owned], settings: { quality: 'standard' } },
  Defaults: { session: 'defaults', entry: 'getDownload', args: [TITLES.owned] },
  'No confirmation setting exists': { title: TITLES.credit },
  'Settings screen is accessible': {},
};

// ---------------------------------------------------------------- world state

Before(function ({ pickle }) {
  this.mockStoreScenario = pickle.name;
});

/** Per-scenario state on the world. */
export function ms(world) {
  world.mockstore ??= { logs: [], script: { outcome: 'complete' }, signInCalls: [], sessions: new Set() };
  return world.mockstore;
}

export function caseOf(world) {
  const c = CASES[world.mockStoreScenario];
  assert.ok(c, `no CASES entry for the scenario "${world.mockStoreScenario}" in tools/test/support/mock-store-plugin.js`);
  return c;
}

export const titleId = (id) => TITLE_ALIASES[id] ?? id;

// ---------------------------------------------------------------- build and load

/** Builds the plugin in a scratch copy and loads it in a MockHost made from its manifest. */
export async function loadPlugin(world) {
  if (!world.repoDir) world.createFixtureRepo();
  const s = ms(world);
  if (!existsSync(join(PLUGIN_DIR, 'manifest.json'))) {
    throw new Error(`mock store plugin not found: ${PLUGIN_DIR}/manifest.json does not exist (REF-502 scaffolds it)`);
  }
  const dir = join(world.repoDir, 'plugin');
  cpSync(PLUGIN_DIR, dir, { recursive: true, filter: (p) => !/(^|\/)(node_modules|dist)(\/|$)/.test(p.slice(PLUGIN_DIR.length)) });
  // A plugin that imports the SDK resolves it from node_modules: point that at the repository's SDK.
  mkdirSync(join(dir, 'node_modules', ...sdkImportName().split('/').slice(0, -1)), { recursive: true });
  const link = join(dir, 'node_modules', sdkImportName());
  if (!existsSync(link)) symlinkSync(sdkDir, link);
  const built = spawnSync(process.execPath, [requireCli(), 'build', dir], { encoding: 'utf8' });
  assert.equal(built.status, 0, `golpo-plugin build failed:\n${built.stdout}${built.stderr}`);
  const manifest = JSON.parse(readFileSync(join(dir, 'manifest.json'), 'utf8'));
  const sdk = await loadSdk();
  const fixturesDir = join(dir, 'fixtures');
  assert.ok(existsSync(fixturesDir), `mock store plugin fixtures not found: ${PLUGIN_DIR}/fixtures does not exist (REF-503 records them)`);
  const clock = new sdk.MockClock();
  const mock = new sdk.MockHost({
    manifest,
    fixturesDir,
    clock,
    onLog: (e) => s.logs.push(e),
    openSignIn: (args) => signInSheet(s, args),
  });
  Object.assign(s, { sdk, dir, manifest, mock, clock, bundle: readFileSync(join(dir, manifest.bundle.file)), fixturesDir });
  return s;
}

export async function engineOf(s) {
  s.engine ??= await s.mock.load(s.bundle, { entryPoints: ENTRY_POINTS });
  return s.engine;
}

// ---------------------------------------------------------------- the scripted sign-in sheet

/**
 * `host.auth.openSignIn` as the host answers it: the argument and sign-in domain checks of host API 3.6, then
 * the user's outcome from `s.script` (complete: the store's page redirects to the callback with `code` and the
 * `state` the plugin sent; cancel: the sheet is closed). The authorize request the plugin built is kept in
 * `s.authorize` for the steps to check (client, redirect address, state, PKCE).
 */
function signInSheet(s, args) {
  s.signInCalls.push(args);
  const { HostCallRejection } = s.sdk;
  const fault = (reason) => new HostCallRejection({ code: 'plugin-fault', reason, message: `openSignIn refused: ${reason}` });
  const [arg, ...extra] = args;
  const keys = typeof arg === 'object' && arg !== null ? Object.keys(arg) : [];
  if (extra.length > 0 || keys.length === 0 || keys.some((k) => !['url', 'captureCookies'].includes(k)) || typeof arg.url !== 'string') {
    throw fault('invalid-argument');
  }
  let url;
  try {
    url = new URL(arg.url);
  } catch {
    throw fault('sign-in-domain-not-allowed');
  }
  const domains = s.manifest.permissions?.signIn ?? [];
  if (arg.url.length > 4096 || url.protocol !== 'https:' || url.port !== '' || url.username !== '' || !domains.includes(url.hostname)) {
    throw fault('sign-in-domain-not-allowed');
  }
  s.authorize = { url, params: Object.fromEntries(url.searchParams) };
  if (s.script.outcome === 'cancel') {
    throw new HostCallRejection({ code: 'auth-required', reason: 'cancelled', message: 'The sign-in sheet was closed' });
  }
  const redirect = url.searchParams.get('redirect_uri') ?? '';
  const state = url.searchParams.get('state') ?? '';
  return { callbackUrl: `${redirect}?code=${encodeURIComponent(s.script.code)}&state=${encodeURIComponent(state)}`, cookies: [] };
}

// ---------------------------------------------------------------- calling entry points

/** Every `host.fetch` request the plugin made so far, parsed. */
export function requests(s) {
  return (s.mock.fetch?.requests ?? []).map((r) => {
    const url = new URL(r.url);
    const body = r.body;
    let json;
    let form;
    if (body !== undefined) {
      try {
        json = JSON.parse(body);
      } catch {
        form = Object.fromEntries(new URLSearchParams(body));
      }
    }
    return { method: r.method, raw: r.url, url, host: url.hostname, path: url.pathname.replace(/\/+$/, ''), query: Object.fromEntries(url.searchParams), headers: r.headers, body, json, form };
  });
}

export const isPath = (r, path) => r.path === path || r.path.startsWith(`${path}/`);
export const protectedRequest = (r) =>
  [WIRE.account, WIRE.library, WIRE.purchases].some((p) => isPath(r, p)) || /^\/v1\/titles\/[^/]+\/licence$/.test(r.path);

const knownTokens = (s) => [...s.sessions].flatMap((n) => {
  const t = sessionOf(n);
  return [t.access, t.refresh, t.access2, t.refresh2];
});

/** Checks every rule that holds for all calls: hosts, HTTPS, bearer on protected routes, no token in a URL, in logs, storage or settings. */
export function assertCallRules(s) {
  s.mock.assertNoUnmatched();
  const tokens = knownTokens(s);
  for (const r of requests(s)) {
    assert.equal(r.url.protocol, 'https:', `${r.raw} is not HTTPS`);
    assert.ok(hostAllowed(r.host, ALLOWED_HOSTS), `${r.raw} is not on the declared hosts ${ALLOWED_HOSTS.join(', ')}`);
    for (const t of tokens) assert.ok(!r.raw.includes(t), `a token is in the URL ${r.raw.split('?')[0]}`);
    if (protectedRequest(r)) assert.match(r.headers.authorization ?? '', /^Bearer \S+$/i, `${r.method} ${r.path} carries no bearer token`);
    if (isPath(r, '/oauth')) assert.equal(r.headers.authorization, undefined, 'the token endpoints take no Authorization header');
  }
  const elsewhere = JSON.stringify([s.mock.storage.snapshot(), s.mock.settings.all(), s.logs]);
  for (const t of tokens) assert.ok(!elsewhere.includes(t), `a token value reached host.storage, the settings or the logs: ${t}`);
}

/**
 * Calls an entry point. Stores `s.result` or `s.error` ({ code, reason, retryAfterSeconds, fault }) and applies the
 * rules that hold for every call (assertCallRules).
 */
export async function callEntry(world, entry, args = []) {
  const s = ms(world);
  const engine = await engineOf(s);
  s.result = undefined;
  s.error = undefined;
  s.lastEntry = entry;
  s.callMark = requests(s).length;
  try {
    s.result = await engine.call(entry, args);
  } catch (e) {
    if (!(e instanceof s.sdk.PluginFault)) throw e;
    const t = e.thrown ?? {};
    s.error = { code: t.code ?? e.code, reason: t.reason ?? e.reason, retryAfterSeconds: t.retryAfterSeconds, origin: t.origin, fault: e };
  }
  assertCallRules(s);
  return s;
}

/** The requests made by the last call. */
export const lastCallRequests = (s) => requests(s).slice(s.callMark);

/** Asserts the last call rejected with this code and reason (as the plugin threw them). */
export function assertRejected(world, code, reason, extra = {}) {
  const { error, result } = ms(world);
  assert.ok(error, `expected a rejection with ${code} reason ${reason}, got a result: ${JSON.stringify(result)?.slice(0, 300)}`);
  assert.equal(error.code, code, `rejection code (${error.fault})`);
  if (reason != null) assert.equal(error.reason, reason, `rejection reason (${error.fault})`);
  for (const [k, v] of Object.entries(extra)) assert.equal(error[k], v, `rejection ${k}`);
}

export function assertResolved(world) {
  const { error, result } = ms(world);
  assert.ok(!error, `expected a result, got ${error?.code} reason ${error?.reason}: ${error?.fault?.message}`);
  return result;
}

/** Signs in as session `name` through the plugin's own signIn, with the scripted sheet and the recorded exchange. */
export async function signInAs(world, name) {
  const s = ms(world);
  s.sessions.add(name);
  s.session = sessionOf(name);
  s.script = { outcome: 'complete', code: s.session.code };
  await callEntry(world, 'signIn', []);
  assertResolved(world);
  return s.session;
}

/** The common set-up and call of a scenario, from its CASES entry. */
export async function drive(world) {
  const c = caseOf(world);
  const s = ms(world);
  if (c.settings) s.mock.settings.setValues(c.settings);
  if (c.session) await signInAs(world, c.session);
  if (c.advanceMs) s.clock.advance(c.advanceMs);
  if (c.entry) await callEntry(world, c.entry, c.args ?? []);
  return s;
}

export const secretsOf = (s) => s.mock.secureStorage.snapshot();
export const logsText = (s) => JSON.stringify(s.logs);

// ---------------------------------------------------------------- recorded fixtures

/** Every recorded fixture of the plugin (parsed by the SDK). */
export function recorded(s) {
  return s.sdk.loadFixtureDir(s.fixturesDir);
}

/**
 * The first recorded response (JSON body) for a request: method, path and, when given, the bearer token or the
 * query parameters the fixture pins.
 */
export function recordedJson(s, { method = 'GET', path, bearer, query }) {
  for (const f of recorded(s)) {
    if (f.request.method !== method || f.target.path.replace(/\/+$/, '') !== path || f.response === undefined) continue;
    if (bearer !== undefined && f.request.headers?.authorization !== `Bearer ${bearer}`) continue;
    if (query !== undefined) {
      const got = Object.fromEntries(new URLSearchParams(f.target.query ?? ''));
      if (Object.entries(query).some(([k, v]) => got[k] !== v)) continue;
    }
    const body = f.response.body;
    if (body !== undefined && typeof body === 'object' && 'json' in body) return body.json;
    if (typeof body === 'string') return JSON.parse(body);
  }
  throw new Error(`no recorded JSON response for ${method} ${path} ${JSON.stringify({ bearer, query })} in ${s.fixturesDir}`);
}

export function mockStoreHostAllowed(host) {
  return hostAllowed(host, ALLOWED_HOSTS);
}

After(async function () {
  await this.mockstore?.engine?.dispose();
});
