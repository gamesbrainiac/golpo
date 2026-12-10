import { spawnSync } from 'node:child_process';
import { cpSync, existsSync, mkdirSync, readFileSync, symlinkSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import assert from 'node:assert/strict';
import { After } from '@cucumber/cucumber';
import { hostAllowed, loadSdk, tickingClock } from './librivox.js';
import { requireCli, sdkDir, sdkImportName } from './sdk.js';

// Support for the @plugin-gutenberg step definitions (task TXT-401). They drive the first-party
// Project Gutenberg plugin through the plugin SDK's harness, exactly as the LibriVox steps do: the
// plugin is BUILT with `golpo-plugin build` (in a scratch copy, so the repository is never
// modified) and loaded in a MockHost made from its own manifest, with host.fetch answered from the
// plugin's recorded fixtures. Until the plugin exists (TXT-405 scaffolds it, TXT-406 records the
// fixtures, TXT-407 to TXT-411 implement it) every step that needs it fails with "Gutenberg plugin
// not found". Deferred scenarios never reach these steps (tools/bdd/tooling-skip.js); TXT-414
// removes the @wip tags.
//
// The contract this file assumes of the plugin (the implementing tasks may adjust it HERE, in this
// one file, when they make the scenarios pass):
//   plugins/org.golpo.gutenberg/        manifest.json, src/ (entry src/index.ts), fixtures/
//   entry points                         searchTexts, getTextDownload (globals of the bundle)
//   manifest                             id org.golpo.gutenberg, name "Project Gutenberg", capabilities
//                                        ["texts"], network ["gutenberg.org", "www.gutenberg.org"],
//                                        secureStorage false, a description saying the books are in the
//                                        public domain in the United States, settings `epubImages`
//                                        (boolean, "EPUB without images", default false) and `language`
//                                        (enum, "Language", options Any, English, French, German, Spanish,
//                                        Italian, Dutch, Portuguese, default Any)
//   fixtures                             replayed by request; the inputs below (CASES) select the
//                                        recorded or hand-written response of each scenario
//   app/assets/plugins/org.golpo.gutenberg.golpo   the bundled package (TXT-413)
// Fixtures answer a request with the first unused matching entry and repeat the last one, so a
// case that needs two answers in a row lists them in order in one fixture file. The harness gives
// the plugin a clock that moves 100 ms each time it is read, because a sandboxed plugin has no
// timers and waits for its 2 second request spacing by polling host calls.

const root = resolve(dirname(fileURLToPath(import.meta.url)), '../../..');
export const PLUGIN_DIR = join(root, 'plugins/org.golpo.gutenberg');
export const BUNDLED_PACKAGE = join(root, 'app/assets/plugins/org.golpo.gutenberg.golpo');
export const ENTRY_POINTS = ['searchTexts', 'getTextDownload'];
/** Entry points of the other capabilities: none may exist (spec: no audiobook entry points). */
export const OTHER_ENTRY_POINTS = [
  'search',
  'getDetails',
  'getDownload',
  'signIn',
  'signOut',
  'getAccount',
  'acquire',
  'lookupMetadata',
  'pushProgress',
  'pullProgress',
];
/** Hosts the manifest must allow (spec: package and permissions). */
export const ALLOWED_HOSTS = ['gutenberg.org', 'www.gutenberg.org'];
export const PLUGIN_ID = 'org.golpo.gutenberg';
export const APP_VERSION = '1.0.0';
export const MINUTE_MS = 60000;
export const HOUR_MS = 60 * MINUTE_MS;
export const MAX_DESCRIPTOR_BYTES = 104857600;
export const STORAGE_QUOTA_BYTES = 1048576;
export const STORAGE_ENTRY_OVERHEAD_BYTES = 64;

/**
 * The inputs that select each scenario's fixtures. PROVISIONAL (ids and texts are not recorded
 * yet): TXT-406 records or writes the fixtures for exactly these inputs, or changes them here.
 */
export const CASES = {
  titleQuery: 'dracula',
  author: 'Bram Stoker',
  /** Free text of the language scenarios; the fixtures hold German (`de`) and French (`fr`) answers for it. */
  languageQueryText: 'faust',
  /** The catalogue answers a search with no entries. */
  noMatches: 'zzz-no-such-ebook',
  /** Ten entries, one without a title. */
  oneMalformed: 'one-malformed-entry',
  /** HTML error page with status 200. */
  htmlPage: 'html-error-page',
  /** 429 with `Retry-After: 30`. */
  rateLimited: 'rate-limited-30',
  retryAfterSeconds: 30,
  /** 403 to the catalogue request. */
  blocked: 'blocked-403',
  blockedRetryAfterSeconds: 3600,
  /** 500. */
  serverError: 'server-error',
  /** 200 first, then the transport fails offline, for the same request. */
  cachedSearch: 'cached-search',
  /** The transport fails offline and nothing was cached. */
  uncachedOffline: 'uncached-offline',
  /** A burst: two different title queries. */
  burst: ['dracula', 'frankenstein'],
  /** Two different searches whose cached results have (about) the same size, for the quota scenario. */
  quota: ['quota-1', 'quota-2'],
  /** An ebook with EPUB (with images), Kindle and plain text, and with the author "Stoker, Bram, 1847-1912". */
  threeFormats: '345',
  /** An ebook with no Kindle file, and one the catalogue does not know any more. */
  noMobi: '10001',
  unknownEbook: '999999999',
  /** A search that returns an ebook credited to nobody, and one offering only formats outside EPUB, MOBI and TXT. */
  anonymous: 'anonymous-work',
  anonymousId: '10002',
  unmappable: 'unmappable-formats-only',
  unmappableId: '10003',
  /** The catalogue's page size (spec: at most 25 per page). */
  pageSize: 25,
  /** At most this many requests for one entry-point call (spec: respectful use). */
  maxRequestsPerCall: 2,
  minSpacingMs: 2000,
  /** The EPUB file variant chosen by the setting "EPUB without images". */
  noImagesUrl: /noimages/,
  /** The raw catalogue spellings the name and language scenarios start from. */
  rawAuthor: 'Stoker, Bram, 1847-1912',
  /** Labels of the formats (spec: format mapping). */
  labels: { epub: 'EPUB with images', epubNoImages: 'EPUB without images', mobi: 'Kindle (MOBI)', txt: 'Plain text' },
  /** Setting labels and the language options (spec: settings). */
  settingLabels: { epubImages: 'EPUB without images', language: 'Language' },
  languageOptions: ['Any', 'English', 'French', 'German', 'Spanish', 'Italian', 'Dutch', 'Portuguese'],
};

/**
 * The documented catalogue and file endpoints (spec: site policy compliance; design D13). The
 * policy review of TXT-412 may change them (for example to a catalogue snapshot); adjust them here.
 */
export const ENDPOINTS = {
  catalogue: [
    /^https:\/\/www\.gutenberg\.org\/ebooks\/search\.opds\/(\?[^#]*)?$/,
    /^https:\/\/www\.gutenberg\.org\/ebooks\/\d+\.opds$/,
  ],
  files: [
    /^https:\/\/www\.gutenberg\.org\/cache\/epub\/\d+\/[^?#]+$/,
    /^https:\/\/www\.gutenberg\.org\/ebooks\/\d+\.(epub3?\.(images|noimages)|kindle\.(images|noimages)|txt\.utf-8)$/,
  ],
};

export { hostAllowed, loadSdk, tickingClock };

/** Per-scenario Gutenberg state on the world. */
export function gb(world) {
  world.gutenberg ??= { logs: [] };
  return world.gutenberg;
}

/**
 * Builds the plugin in a scratch copy and loads it in a MockHost made from its manifest. Fails with
 * "Gutenberg plugin not found" until TXT-405 creates plugins/org.golpo.gutenberg/.
 */
export async function loadPlugin(world, { clock } = {}) {
  if (!world.repoDir) world.createFixtureRepo();
  const s = gb(world);
  if (!existsSync(join(PLUGIN_DIR, 'manifest.json'))) {
    throw new Error(`Gutenberg plugin not found: ${PLUGIN_DIR}/manifest.json does not exist (TXT-405 scaffolds it)`);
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
  const hasFixtures = existsSync(fixturesDir);
  const theClock = clock ?? tickingClock(sdk.MockClock);
  const mock = new sdk.MockHost({
    manifest,
    ...(hasFixtures ? { fixturesDir } : {}),
    clock: theClock,
    appVersion: APP_VERSION,
    onLog: (e) => s.logs.push(e),
  });
  Object.assign(s, {
    sdk,
    dir,
    manifest,
    mock,
    hasFixtures,
    clock: theClock,
    bundle: readFileSync(join(dir, manifest.bundle.file)),
  });
  return s;
}

/** The engine, loaded on first use; loading fails when the bundle lacks `searchTexts` or `getTextDownload`. */
export async function engineOf(s) {
  s.engine ??= await s.mock.load(s.bundle, { entryPoints: ENTRY_POINTS });
  return s.engine;
}

/** The `host.fetch` calls the plugin made, with the URL and the clock time each was answered. */
export function fetchCalls(s) {
  return s.mock.calls.filter((c) => c.member === 'fetch').map((c) => ({ url: String(c.args[0]), time: c.time, ok: c.ok }));
}

function assertAllowedHost(url) {
  const { protocol, hostname } = new URL(url);
  assert.equal(protocol, 'https:', `${url} is not HTTPS`);
  assert.ok(hostAllowed(hostname, ALLOWED_HOSTS), `${url} is not on the declared hosts ${ALLOWED_HOSTS.join(', ')}`);
}

/**
 * Calls an entry point. Stores `s.result` or `s.error` ({ code, reason, retryAfterSeconds, fault },
 * as the plugin threw them) and checks the per-call request cap and the allowlist of the spec.
 */
export async function callEntry(world, entry, args) {
  const s = gb(world);
  if (ENTRY_POINTS.includes(entry) && !s.hasFixtures) {
    throw new Error(`Gutenberg fixtures not found: ${PLUGIN_DIR}/fixtures does not exist (TXT-406 records them)`);
  }
  const engine = await engineOf(s);
  const before = fetchCalls(s).length;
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

export function searchTexts(world, query, page = null) {
  return callEntry(world, 'searchTexts', [query, page]);
}

export function getTextDownload(world, id, format) {
  return callEntry(world, 'getTextDownload', [id, format]);
}

/** Asserts the last call rejected with this code and reason (as the plugin threw them). */
export function assertRejected(world, code, reason, extra = {}) {
  const { error, result } = gb(world);
  assert.ok(error, `expected a rejection with ${code} reason ${reason}, got a result: ${JSON.stringify(result)?.slice(0, 300)}`);
  assert.equal(error.code, code, `rejection code (${error.fault})`);
  if (reason !== undefined) assert.equal(error.reason, reason, `rejection reason (${error.fault})`);
  for (const [k, v] of Object.entries(extra)) assert.equal(error[k], v, `rejection ${k}`);
}

/** Asserts the last call resolved and returns its value. */
export function assertResolved(world) {
  const { error, result } = gb(world);
  assert.ok(!error, `expected a result, got ${error?.code} reason ${error?.reason}: ${error?.fault?.message}`);
  return result;
}

/** The item with this id of a search page, failing with the ids that were returned. */
export function itemOf(page, id) {
  const item = page.items.find((i) => i.id === id);
  assert.ok(item, `ebook ${id} is in the results; ids: ${page.items.map((i) => i.id).join(', ')}`);
  return item;
}

/** The declaration of a setting in the manifest. */
export function settingOf(s, key) {
  const declared = (s.manifest.settings ?? []).find((x) => x.key === key);
  assert.ok(declared, `the manifest declares the setting ${key}`);
  return declared;
}

After(async function () {
  await this.gutenberg?.engine?.dispose();
});
