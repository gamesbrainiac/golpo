import { spawnSync } from 'node:child_process';
import { cpSync, existsSync, mkdirSync, readFileSync, rmSync, symlinkSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import assert from 'node:assert/strict';
import { After } from '@cucumber/cucumber';
import { buildDevelopmentPlugin } from '../../e2e-android/fixtures.mjs';
import { hostAllowed, loadSdk, tickingClock } from './librivox.js';
import { requireCli, sdkDir, sdkImportName } from './sdk.js';

// Support for the @plugin-gutenberg step definitions (task TXT-401, revised for the frozen-catalogue
// demonstration of design D13). They drive the first-party Project Gutenberg plugin through the
// plugin SDK's harness, exactly as the LibriVox steps do: the plugin is BUILT with
// `golpo-plugin build` (in a scratch copy, so the repository is never modified) and loaded in a
// MockHost made from its own manifest, with NO fetch fixtures: the plugin searches its frozen index
// and builds descriptors without any request, so any host.fetch is unmatched and fails the step.
// Until the plugin exists (TXT-405 scaffolds it) every step that needs it fails with "Gutenberg
// plugin not found". Deferred scenarios never reach these steps (tools/bdd/tooling-skip.js);
// TXT-414 removes the last @wip tags.
//
// The contract this file assumes of the plugin (the implementing tasks may adjust it HERE, in this
// one file, when they make the scenarios pass):
//   plugins/org.golpo.gutenberg/        manifest.json, src/ (entry src/index.ts), no fixtures/
//   src/catalogue/index.generated.ts     the frozen index (CATALOGUE_DATE, CATALOGUE), written once by
//                                        scripts/build-catalogue.mjs (TXT-406 writes it, TXT-407 runs it)
//   catalogue/provenance.json            date, source URL, row counts, sha256 of source and index
//   test/fixtures/catalogue-sample.csv   the hand-written catalogue sample the generator is tested on
//   src/contact.ts                       the User-Agent contact; the placeholder is under `.invalid`
//   entry points                         searchTexts, getTextDownload (globals of the bundle)
//   manifest                             id org.golpo.gutenberg, name "Project Gutenberg", capabilities
//                                        ["texts"], network ["www.gutenberg.org"] (plus the file host
//                                        TXT-411 records, if any), secureStorage false, a description
//                                        saying it is a demonstration plugin with a frozen catalogue
//                                        copy of CATALOGUE_DATE and that the books are in the public
//                                        domain in the United States, settings `epubImages` (boolean,
//                                        "EPUB without images", default false) and `language` (enum,
//                                        "Language", options Any, English, French, German, Spanish,
//                                        Italian, Dutch, Portuguese, default Any)
//   app/assets/plugins/org.golpo.gutenberg.golpo   the bundled package (TXT-413)

const root = resolve(dirname(fileURLToPath(import.meta.url)), '../../..');
export const PLUGIN_DIR = join(root, 'plugins/org.golpo.gutenberg');
const COMMITTED_PACKAGE = join(root, 'app/assets/plugins/org.golpo.gutenberg.golpo');
let built;

/** The package a development build has: the committed one, or, while the app's bundle is that of a release, one built now. */
export function bundledPackage() {
  if (existsSync(COMMITTED_PACKAGE)) return COMMITTED_PACKAGE;
  if (built === undefined) {
    built = buildDevelopmentPlugin('org.golpo.gutenberg', root);
    process.on('exit', () => rmSync(built, { recursive: true, force: true }));
  }
  return join(built, 'org.golpo.gutenberg.golpo');
}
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
/** Hosts the manifest must allow (spec: package and permissions; TXT-411 may add the observed file host). */
export const ALLOWED_HOSTS = ['www.gutenberg.org'];
export const PLUGIN_ID = 'org.golpo.gutenberg';
export const APP_VERSION = '1.0.0';
export const MINUTE_MS = 60000;
export const DAY_MS = 24 * 60 * MINUTE_MS;
export const MAX_DESCRIPTOR_BYTES = 104857600;

/** The frozen catalogue (design D13). */
export const INDEX_MODULE = join(PLUGIN_DIR, 'src/catalogue/index.generated.ts');
export const PROVENANCE = join(PLUGIN_DIR, 'catalogue/provenance.json');
export const GENERATOR = join(PLUGIN_DIR, 'scripts/build-catalogue.mjs');
export const SAMPLE_CATALOGUE = join(PLUGIN_DIR, 'test/fixtures/catalogue-sample.csv');
export const INDEX_BUDGET_BYTES = 2000000;
export const CONTACT_FILE = join(PLUGIN_DIR, 'src/contact.ts');
export const BUNDLED_INDEX = join(root, 'app/assets/plugins/index.json');

/**
 * The inputs of the scenarios. The ids must be in the frozen index; TXT-407 changes them here if
 * the cut left one out.
 */
export const CASES = {
  titleQuery: 'dracula',
  author: 'Bram Stoker',
  /** A broad query with far more than one page of matches (the frozen index holds only two Dracula titles). */
  pagingQuery: 'the',
  /** Free text of the language scenarios; the index holds German (`de`) and French (`fr`) ebooks for it. */
  languageQueryText: 'faust',
  /** Matches no ebook of the index. */
  noMatches: 'zzz-no-such-ebook',
  /** Dracula: offered as EPUB (with images), Kindle and plain text. */
  threeFormats: '345',
  /** An id the frozen index does not know. */
  unknownEbook: '999999999',
  /** The page size (spec: at most 25 per page). */
  pageSize: 25,
  /** The plugin sends no request at all (design D13). */
  maxRequestsPerCall: 0,
  /** The EPUB file variant chosen by the setting "EPUB without images". */
  noImagesUrl: /noimages/,
  /** The raw catalogue spelling the name scenario starts from (a row of the sample catalogue). */
  rawAuthor: 'Stoker, Bram, 1847-1912',
  /** Labels of the formats (spec: format mapping). */
  labels: { epub: 'EPUB with images', epubNoImages: 'EPUB without images', mobi: 'Kindle (MOBI)', txt: 'Plain text' },
  /** Setting labels and the language options (spec: settings). */
  settingLabels: { epubImages: 'EPUB without images', language: 'Language' },
  languageOptions: ['Any', 'English', 'French', 'German', 'Spanish', 'Italian', 'Dutch', 'Portuguese'],
};

/**
 * The documented file endpoints (spec: text download descriptors; design D13), as observed by hand in
 * plugins/org.golpo.gutenberg/FILE-HOSTS.md: every file is on www.gutenberg.org and the plugin hands out the
 * `/ebooks/<id>.<format>` form only (it redirects to /cache/epub/ on the same host).
 */
export const ENDPOINTS = {
  files: [/^https:\/\/www\.gutenberg\.org\/ebooks\/[1-9]\d*\.(epub3\.images|epub\.noimages|kindle\.images|txt\.utf-8)$/],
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
  const theClock = clock ?? tickingClock(sdk.MockClock);
  // No fetch fixtures: the plugin must never send a request, so any host.fetch stays unmatched.
  const mock = new sdk.MockHost({
    manifest,
    clock: theClock,
    appVersion: APP_VERSION,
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
 * as the plugin threw them) and checks that the plugin sent no request (design D13).
 */
export async function callEntry(world, entry, args) {
  const s = gb(world);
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
  assert.ok(sent.length <= CASES.maxRequestsPerCall, `${entry} sent ${sent.length} requests; the plugin must send none (it searches its frozen index)`);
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
