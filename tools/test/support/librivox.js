import { spawnSync } from 'node:child_process';
import { cpSync, existsSync, mkdirSync, readFileSync, symlinkSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import assert from 'node:assert/strict';
import { After } from '@cucumber/cucumber';
import { requireCli, sdkDir, sdkImportName } from './sdk.js';

// Support for the @plugin-librivox step definitions (task REF-201). They drive the first-party
// LibriVox plugin through the plugin SDK's harness: the plugin is BUILT with `golpo-plugin build`
// (in a scratch copy, so the repository is never modified) and loaded in a MockHost made from its
// own manifest, with host.fetch answered from the plugin's recorded fixtures. Until the plugin
// exists (REF-202 scaffolds it, REF-203 records the fixtures, REF-204 to REF-207 implement it)
// every step that needs it fails with "LibriVox plugin not found". Deferred scenarios never
// reach these steps (tools/bdd/tooling-skip.js); REF-210 removes the @wip tags.
//
// The contract this file assumes of the plugin (the implementing tasks may adjust it HERE, in this
// one file, when they make the scenarios pass):
//   plugins/org.golpo.librivox/          manifest.json, src/ (entry src/index.ts), fixtures/
//   entry points                         search, getDetails, getDownload (globals of the bundle)
//   fixtures                             replayed by request; the inputs below (CASES) select the
//                                        recorded or hand-written response of each scenario
//   app/assets/plugins/org.golpo.librivox.golpo   the bundled package (REF-209)
// Fixtures answer a request with the first unused matching entry and repeat the last one, so a
// case that needs two answers in a row lists them in order in one fixture file.

const root = resolve(dirname(fileURLToPath(import.meta.url)), '../../..');
export const PLUGIN_DIR = join(root, 'plugins/org.golpo.librivox');
export const BUNDLED_PACKAGE = join(root, 'app/assets/plugins/org.golpo.librivox.golpo');
export const ENTRY_POINTS = ['search', 'getDetails', 'getDownload'];

/**
 * The inputs that select each scenario's fixtures. PROVISIONAL (ids and texts are not recorded
 * yet): REF-203 records or writes the fixtures for exactly these inputs, or changes them here.
 */
export const CASES = {
  titleQuery: 'dracula',
  author: 'Bram Stoker',
  /** A title query with a second page (synthetic: the real "dracula" search has one hit). */
  pagedQuery: 'synthetic-paged',
  /** The catalogue's "not found" body. */
  noMatches: 'zzz-no-such-recording',
  /** Ten records, one without a title. */
  oneMalformed: 'one-malformed-record',
  /** HTML error page with status 200. */
  htmlPage: 'html-error-page',
  /** 429 with `Retry-After: 30`. */
  rateLimited: 'rate-limited-30',
  retryAfterSeconds: 30,
  /** 500. */
  serverError: 'server-error',
  /** 200 first, then the transport fails offline, for the same request. */
  cachedSearch: 'cached-search',
  /** The transport fails offline and nothing was cached. */
  uncachedOffline: 'uncached-offline',
  /** A burst: two different title queries. */
  burst: ['dracula', 'frankenstein'],
  /** LibriVox recordings (ids as the catalogue gives them). */
  details12: '56',
  unknownRecording: '999999999',
  download12: '56',
  downloadNoSize: '10001',
  downloadMissingSection: '10002',
  sections: 12,
  /** A file URL on archive.org that the recorded fixtures redirect to a download server. */
  redirectFrom: 'https://archive.org/download/dracula_librivox/dracula_01_stoker_64kb.mp3',
  /** At most this many requests for one entry-point call (spec: rate limiting). */
  maxRequestsPerCall: 3,
  pageSize: 20,
};

/** Hosts the manifest must allow (spec: package and permissions). */
export const ALLOWED_HOSTS = [
  'librivox.org',
  'archive.org',
  '*.archive.org',
  '*.us.archive.org',
  '*.ca.archive.org',
  // DBR-403: debrid providers and their download hosts (design D8).
  'api.torbox.app',
  'www.premiumize.me',
  '*.energycdn.com',
  '*.weur.tb-cdn.st',
  '*.neur.tb-cdn.st',
  '*.ceur.tb-cdn.st',
  '*.nord.tb-cdn.st',
  '*.seur.tb-cdn.st',
  // NET-102: any public website, for the links the providers hand out. `hostAllowed` below ignores it, so every
  // request of the plugin is still held to the named hosts.
  '*',
];

let sdkModule;
export async function loadSdk() {
  requireCli(); // builds packages/plugin_sdk/dist once per run
  sdkModule ??= await import(pathToFileURL(join(sdkDir, 'dist/index.js')).href);
  return sdkModule;
}

/** Per-scenario LibriVox state on the world. */
export function lv(world) {
  world.librivox ??= { logs: [], calls: 0 };
  return world.librivox;
}

/** A clock that moves 100 ms each time it is read, for plugins that wait by polling host calls. */
export function tickingClock(MockClock, stepMs = 100) {
  const clock = new MockClock();
  const read = clock.now.bind(clock);
  clock.now = () => {
    const t = read();
    clock.advance(stepMs);
    return t;
  };
  return clock;
}

/**
 * Builds the plugin in a scratch copy and loads it in a MockHost made from its manifest. Fails with
 * "LibriVox plugin not found" until REF-202 creates plugins/org.golpo.librivox/.
 */
export async function loadPlugin(world, { clock } = {}) {
  if (!world.repoDir) world.createFixtureRepo();
  const s = lv(world);
  if (!existsSync(join(PLUGIN_DIR, 'manifest.json'))) {
    throw new Error(`LibriVox plugin not found: ${PLUGIN_DIR}/manifest.json does not exist (REF-202 scaffolds it)`);
  }
  const dir = join(world.repoDir, 'plugin');
  cpSync(PLUGIN_DIR, dir, { recursive: true, filter: (p) => !/(^|\/)(node_modules|dist)(\/|$)/.test(p.slice(PLUGIN_DIR.length)) });
  // A plugin that imports the SDK resolves it from node_modules: point that at the repository's SDK.
  const scope = join(dir, 'node_modules', ...sdkImportName().split('/').slice(0, -1));
  mkdirSync(scope, { recursive: true });
  const link = join(dir, 'node_modules', sdkImportName());
  if (!existsSync(link)) symlinkSync(sdkDir, link);
  const built = spawnSync(process.execPath, [requireCli(), 'build', dir], { encoding: 'utf8' });
  assert.equal(built.status, 0, `golpo-plugin build failed:\n${built.stdout}${built.stderr}`);
  const manifest = JSON.parse(readFileSync(join(dir, 'manifest.json'), 'utf8'));
  const sdk = await loadSdk();
  const fixturesDir = join(dir, 'fixtures');
  assert.ok(existsSync(fixturesDir), `LibriVox fixtures not found: ${PLUGIN_DIR}/fixtures does not exist (REF-203 records them)`);
  const theClock = clock ?? new sdk.MockClock();
  const mock = new sdk.MockHost({
    manifest,
    fixturesDir,
    clock: theClock,
    onLog: (e) => s.logs.push(e),
  });
  Object.assign(s, {
    sdk,
    dir,
    manifest,
    mock,
    clock: theClock,
    bundle: readFileSync(join(dir, manifest.bundle.file)),
  });
  return s;
}

/** The engine, loaded on first use with all entry points. */
export async function engineOf(s) {
  s.engine ??= await s.mock.load(s.bundle, { entryPoints: ENTRY_POINTS });
  return s.engine;
}

/**
 * Calls an entry point. Stores `s.result` or `s.error` ({ code, reason, retryAfterSeconds, fault })
 * and checks the per-call request cap of the spec (at most 3 requests for one call).
 */
export async function callEntry(world, entry, args) {
  const s = lv(world);
  const engine = await engineOf(s);
  const before = s.mock.calls.filter((c) => c.member === 'fetch').length;
  s.result = undefined;
  s.error = undefined;
  try {
    s.result = await engine.call(entry, args);
  } catch (e) {
    if (!(e instanceof s.sdk.PluginFault)) throw e;
    const t = e.thrown ?? {};
    s.error = { code: t.code ?? e.code, reason: t.reason ?? e.reason, retryAfterSeconds: t.retryAfterSeconds, fault: e };
  }
  const sent = fetchCalls(s).slice(before);
  assert.ok(sent.length <= CASES.maxRequestsPerCall, `${entry} sent ${sent.length} requests, the spec allows at most ${CASES.maxRequestsPerCall}`);
  s.mock.assertNoUnmatched();
  for (const { url } of sent) assertAllowedHost(url);
  return s;
}

/** True when `host` is matched by an allowlist entry (a `*.` entry matches exactly one more label). */
export function hostAllowed(host, allowlist = ALLOWED_HOSTS) {
  return allowlist.some((entry) =>
    entry.startsWith('*.') ? host.split('.').length === entry.split('.').length && host.endsWith(entry.slice(1)) : host === entry,
  );
}

function assertAllowedHost(url) {
  const { protocol, hostname } = new URL(url);
  assert.equal(protocol, 'https:', `${url} is not HTTPS`);
  assert.ok(hostAllowed(hostname), `${url} is not on the declared hosts ${ALLOWED_HOSTS.join(', ')}`);
}

/** The `host.fetch` calls the plugin made, with the URL and the clock time each was answered. */
export function fetchCalls(s) {
  return s.mock.calls.filter((c) => c.member === 'fetch').map((c) => ({ url: String(c.args[0]), time: c.time, ok: c.ok }));
}

export function search(world, query, page = null) {
  return callEntry(world, 'search', [query, page]);
}

/** Asserts the last call rejected with this code and reason (as the plugin threw them). */
export function assertRejected(world, code, reason, extra = {}) {
  const { error, result } = lv(world);
  assert.ok(error, `expected a rejection with ${code} reason ${reason}, got a result: ${JSON.stringify(result)?.slice(0, 300)}`);
  assert.equal(error.code, code, `rejection code (${error.fault})`);
  if (reason !== undefined) assert.equal(error.reason, reason, `rejection reason (${error.fault})`);
  for (const [k, v] of Object.entries(extra)) assert.equal(error[k], v, `rejection ${k}`);
}

/** Asserts the last call resolved and returns its value. */
export function assertResolved(world) {
  const { error, result } = lv(world);
  assert.ok(!error, `expected a result, got ${error?.code} reason ${error?.reason}: ${error?.fault?.message}`);
  return result;
}

After(async function () {
  await this.librivox?.engine?.dispose();
});
