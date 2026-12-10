import { spawnSync } from 'node:child_process';
import { cpSync, existsSync, mkdirSync, readFileSync, symlinkSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import assert from 'node:assert/strict';
import { After } from '@cucumber/cucumber';
import { hostAllowed, loadSdk } from './librivox.js';
import { requireCli, sdkDir, sdkImportName } from './sdk.js';

// Support for the @plugin-open-library step definitions (task REF-301). They drive the first-party
// Open Library plugin through the plugin SDK's harness, exactly as the LibriVox and Gutenberg steps
// do: the plugin is BUILT with `golpo-plugin build` (in a scratch copy, so the repository is never
// modified) and loaded in a MockHost made from its own manifest, with host.fetch answered from the
// plugin's recorded fixtures. Until the plugin exists (REF-302 scaffolds it and records the
// fixtures, REF-303 to REF-307 implement it) every step that needs it fails with "Open Library
// plugin not found". Deferred scenarios never reach these steps (tools/bdd/tooling-skip.js);
// REF-308 removes the @wip tags.
//
// The contract this file assumes of the plugin (the implementing tasks may adjust it HERE, in this
// one file, when they make the scenarios pass):
//   plugins/org.golpo.openlibrary/      manifest.json, src/ (entry src/index.ts), fixtures/
//   entry point                          lookupMetadata (global of the bundle), argument
//                                        { title, authors, isbn?, asin? } as the gateway sends it
//   manifest                             id org.golpo.openlibrary, capabilities ["metadata"], network
//                                        ["openlibrary.org", "covers.openlibrary.org"], secureStorage false
//   fixtures                             replayed by request; the inputs below (LOOKUPS) select the
//                                        recorded or hand-written response of each scenario
//   app/assets/plugins/org.golpo.openlibrary.golpo   the bundled package (REF-307)
// Fixtures answer a request with the first unused matching entry and repeat the last one, so a
// case that needs two answers in a row (the cached lookup: 200, then the transport fails offline)
// lists them in order in one fixture file.

const root = resolve(dirname(fileURLToPath(import.meta.url)), '../../..');
export const PLUGIN_DIR = join(root, 'plugins/org.golpo.openlibrary');
export const BUNDLED_PACKAGE = join(root, 'app/assets/plugins/org.golpo.openlibrary.golpo');
export const PLUGIN_ID = 'org.golpo.openlibrary';
export const ENTRY_POINTS = ['lookupMetadata'];
/** Entry points of the other capabilities: none may exist (spec: no source capability, no account). */
export const OTHER_ENTRY_POINTS = [
  'search',
  'getDetails',
  'getDownload',
  'signIn',
  'signOut',
  'getAccount',
  'acquire',
  'pushProgress',
  'pullProgress',
  'searchTexts',
  'getTextDownload',
];
/** Hosts the manifest must allow (spec: package and permissions). */
export const ALLOWED_HOSTS = ['openlibrary.org', 'covers.openlibrary.org'];
export const COVERS_HOST = 'covers.openlibrary.org';
export const APP_VERSION = '1.0.0';
export const HOUR_MS = 3600000;

/** An ISBN-13 from its first twelve digits (so no fixture input can carry a typo in the check digit). */
export function isbn13(first12) {
  const sum = [...first12].reduce((t, d, i) => t + Number(d) * (i % 2 ? 3 : 1), 0);
  return `${first12}${(10 - (sum % 10)) % 10}`;
}

/** True when an ISBN-10 or ISBN-13 (hyphens and spaces allowed) has a correct check digit. */
export function isbnValid(text) {
  const s = text.replace(/[-\s]/g, '').toUpperCase();
  if (/^\d{13}$/.test(s)) return isbn13(s.slice(0, 12)) === s;
  if (/^\d{9}[\dX]$/.test(s)) {
    const sum = [...s].reduce((t, c, i) => t + (c === 'X' ? 10 : Number(c)) * (10 - i), 0);
    return sum % 11 === 0;
  }
  return false;
}

/**
 * The lookups (the gateway's argument: { title, authors, isbn? }) that select each scenario's
 * fixtures. PROVISIONAL (nothing is recorded yet): REF-302 records or writes the fixtures for
 * exactly these inputs, or changes them here. The ISBN of the spec's "ISBN match" scenario is
 * 978-0-14-143984-2, whose check digit is wrong (the correct one is 6): the scenario uses
 * 978-0-14-143984-6 and the step checks the checksum, see the report of REF-301.
 */
export const LOOKUPS = {
  isbnMatch: { title: 'Dracula', authors: ['Bram Stoker'], isbn: '978-0-14-143984-6' },
  /** The same book with a wrong check digit: the plugin must ignore the isbn. */
  badChecksum: { title: 'Dracula', authors: ['Bram Stoker'], isbn: '9780141439847' },
  /** The recorded text search; its answer holds more than ten works so the cap is exercised. */
  ranked: { title: 'Dracula', authors: ['Bram Stoker'] },
  noResults: { title: 'zzz-no-such-book', authors: ['Nobody Atall'] },
  /** An edition whose work gives `description: { type: "/type/text", value }`. */
  descriptionObject: { title: 'Synthetic Description Object', authors: ['Test Author'], isbn: isbn13('978000000001') },
  /** A record without publishers and languages. */
  sparse: { title: 'Synthetic Sparse Record', authors: ['Test Author'] },
  /** A record with a cover id, and one with neither a cover id nor an ISBN. */
  withCover: { title: 'Synthetic Cover Record', authors: ['Test Author'] },
  noCover: { title: 'Synthetic No Cover Record', authors: ['Test Author'] },
  /** 429 with `Retry-After: 120`; 503. */
  rateLimited: { title: 'Synthetic Rate Limited 120', authors: ['Test Author'] },
  serverError: { title: 'Synthetic Server Error', authors: ['Test Author'] },
  /** 200 first, then the transport fails offline, for the same request. */
  cached: { title: 'Synthetic Cached Lookup', authors: ['Test Author'] },
  /** The transport fails offline and nothing was cached. */
  uncachedOffline: { title: 'Synthetic Uncached Offline', authors: ['Test Author'] },
  /** Its best candidate is a weak match (below the threshold). */
  weakMatch: { title: 'Synthetic Weak Match', authors: ['Unknown Writer'] },
};

export const CASES = {
  retryAfterSeconds: 120,
  /** The text of the description the `descriptionObject` work gives as an object. */
  descriptionObjectText: 'A synthetic description given as an object with a value field.',
  /** At most this many candidates (spec: lookup by title and author). */
  maxCandidates: 10,
  /** The design's clamp: only an ISBN match reaches confidence 1 (design D7). */
  maxTextConfidence: 0.95,
  /** At most this many requests for one lookup (spec: rate limiting and error mapping). */
  maxRequestsPerCall: 2,
  /** The lookup cache (spec: offline behaviour and caching). */
  cacheAgeMs: 2 * HOUR_MS,
  cacheMaxEntries: 200,
  /**
   * The host's automatic-matching threshold. The spec names none (the host gives it to the caller):
   * this value is an assumption for the plugin-boundary half of "Low confidence needs the user".
   */
  hostThreshold: 0.8,
  /** Query parameters other than the title and author that the design allows (technical ones). */
  technicalParams: ['limit', 'fields'],
  /** Request headers a lookup may carry (spec: no custom identifying headers). */
  allowedHeaders: ['accept'],
  /** Response statuses the recorded fixtures must hold (spec: recorded fixtures). */
  fixtureStatuses: [200, 429, 503],
};

/** The documented Open Library endpoints (design D7). Adjust here if the implementation differs. */
export const ENDPOINTS = {
  isbn: /^https:\/\/openlibrary\.org\/isbn\/(\d{13}|\d{9}[\dX])\.json$/,
  search: /^https:\/\/openlibrary\.org\/search\.json(\?[^#]*)?$/,
  work: /^https:\/\/openlibrary\.org\/works\/OL\w+W\.json$/,
  cover: /^https:\/\/covers\.openlibrary\.org\/b\/(id|isbn)\/[\w-]+-L\.jpg$/,
};

export { hostAllowed, loadSdk };

/** Per-scenario Open Library state on the world. */
export function ol(world) {
  world.openLibrary ??= { logs: [] };
  return world.openLibrary;
}

/**
 * Builds the plugin in a scratch copy and loads it in a MockHost made from its manifest. Fails with
 * "Open Library plugin not found" until REF-302 creates plugins/org.golpo.openlibrary/.
 */
export async function loadPlugin(world, { clock } = {}) {
  if (!world.repoDir) world.createFixtureRepo();
  const s = ol(world);
  if (!existsSync(join(PLUGIN_DIR, 'manifest.json'))) {
    throw new Error(`Open Library plugin not found: ${PLUGIN_DIR}/manifest.json does not exist (REF-302 scaffolds it)`);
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
  const theClock = clock ?? new sdk.MockClock();
  const mock = new sdk.MockHost({
    manifest,
    ...(hasFixtures ? { fixturesDir } : {}),
    clock: theClock,
    appVersion: APP_VERSION,
    onLog: (e) => s.logs.push(e),
  });
  Object.assign(s, { sdk, dir, manifest, mock, hasFixtures, clock: theClock, bundle: readFileSync(join(dir, manifest.bundle.file)) });
  return s;
}

/** The engine, loaded on first use; loading fails when the bundle lacks `lookupMetadata`. */
export async function engineOf(s) {
  s.engine ??= await s.mock.load(s.bundle, { entryPoints: ENTRY_POINTS });
  return s.engine;
}

/** The `host.fetch` calls the plugin made, with the URL, options and the clock time each was answered. */
export function fetchCalls(s) {
  return s.mock.calls.filter((c) => c.member === 'fetch').map((c) => ({ url: String(c.args[0]), options: c.args[1] ?? {}, time: c.time, ok: c.ok }));
}

/** The decoded query parameters of a URL, as a list of [name, value] (a `+` is a space). */
export function paramsOf(url) {
  return [...new URL(url).searchParams.entries()];
}

function assertAllowedHost(url) {
  const { protocol, hostname, username, password, hash } = new URL(url);
  assert.equal(protocol, 'https:', `${url} is not HTTPS`);
  assert.ok(hostAllowed(hostname, ALLOWED_HOSTS), `${url} is not on the declared hosts ${ALLOWED_HOSTS.join(', ')}`);
  assert.ok(!username && !password && !hash, `${url} carries user info or a fragment`);
}

/**
 * Calls `lookupMetadata` (or another entry point). Stores `s.result` or `s.error` ({ code, reason,
 * retryAfterSeconds, fault }, as the plugin threw them) and checks, on every call, the per-call
 * request cap, the HTTPS-only and allowlist rules and that no request went unanswered by a fixture.
 */
export async function callEntry(world, entry, args) {
  const s = ol(world);
  if (ENTRY_POINTS.includes(entry) && !s.hasFixtures) {
    throw new Error(`Open Library fixtures not found: ${PLUGIN_DIR}/fixtures does not exist (REF-302 records them)`);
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
  s.lastRequests = sent;
  return s;
}

/** Runs `lookupMetadata` with the gateway's argument shape and remembers the lookup. */
export function lookup(world, query) {
  ol(world).query = query;
  return callEntry(world, 'lookupMetadata', [query]);
}

/** Asserts the last call rejected with this code and reason (as the plugin threw them). */
export function assertRejected(world, code, reason, extra = {}) {
  const { error, result } = ol(world);
  assert.ok(error, `expected a rejection with ${code} reason ${reason}, got a result: ${JSON.stringify(result)?.slice(0, 300)}`);
  assert.equal(error.code, code, `rejection code (${error.fault})`);
  if (reason !== undefined) assert.equal(error.reason, reason, `rejection reason (${error.fault})`);
  for (const [k, v] of Object.entries(extra)) assert.equal(error[k], v, `rejection ${k}`);
}

/** Asserts the last call resolved to a valid candidate list (contract shape) and returns it. */
export function assertCandidates(world) {
  const { error, result } = ol(world);
  assert.ok(!error, `expected candidates, got ${error?.code} reason ${error?.reason}: ${error?.fault?.message}`);
  assert.ok(Array.isArray(result), `a list of candidates, got ${JSON.stringify(result)?.slice(0, 200)}`);
  assert.ok(result.length <= CASES.maxCandidates, `at most ${CASES.maxCandidates} candidates, got ${result.length}`);
  const ids = new Set();
  result.forEach((c, i) => {
    const at = `candidate ${i} (${JSON.stringify(c)?.slice(0, 200)})`;
    assert.ok(typeof c.id === 'string' && c.id.length >= 1 && c.id.length <= 256, `${at}: id`);
    assert.ok(!ids.has(c.id), `${at}: duplicate id`);
    ids.add(c.id);
    assert.ok(typeof c.title === 'string' && c.title.length > 0, `${at}: title`);
    assert.ok(Array.isArray(c.authors) && c.authors.every((a) => typeof a === 'string'), `${at}: authors`);
    // The contract requires `availability` on every item, candidates included (the spec's field list omits it).
    assert.ok(c.availability === 'free' || c.availability === 'owned' || Number.isInteger(c.availability?.credits), `${at}: availability`);
    assert.ok(typeof c.confidence === 'number' && c.confidence >= 0 && c.confidence <= 1, `${at}: confidence in 0..1`);
    if (i > 0) assert.ok(result[i - 1].confidence >= c.confidence, `${at}: ordered by descending confidence`);
    for (const k of ['description', 'publisher', 'language']) if (k in c) assert.equal(typeof c[k], 'string', `${at}: ${k}`);
    if (c.description !== undefined) assert.doesNotMatch(c.description, /<\/?[a-z][^>]*>|\[object Object\]|\/type\/text/i, `${at}: plain-text description`);
    if (c.releaseDate !== undefined) assert.match(c.releaseDate, /^\d{4}(-\d{2}(-\d{2})?)?$/, `${at}: releaseDate`);
    if (c.language !== undefined) assert.match(c.language, /^[a-z]{2,3}(-[A-Za-z0-9]+)*$/, `${at}: language is a BCP 47 tag`);
    if (c.series !== undefined) assert.ok(typeof c.series.name === 'string' && c.series.name.length > 0, `${at}: series`);
    if (c.coverUrl !== undefined) {
      const u = new URL(c.coverUrl);
      assert.equal(u.protocol, 'https:', `${at}: coverUrl is HTTPS`);
      assert.equal(u.hostname, COVERS_HOST, `${at}: coverUrl is on ${COVERS_HOST}`);
    }
  });
  return result;
}

/** The normalised form used to compare titles and names (lower case, no punctuation). */
export const normal = (text) =>
  text
    .toLowerCase()
    .replace(/[^\p{L}\p{N}\s]/gu, '')
    .replace(/\s+/g, ' ')
    .trim();

After(async function () {
  await this.openLibrary?.engine?.dispose();
});
