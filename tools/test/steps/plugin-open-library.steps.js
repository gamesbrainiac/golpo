import { Given, When, Then } from '@cucumber/cucumber';
import { existsSync, readFileSync, readdirSync } from 'node:fs';
import { join } from 'node:path';
import { spawnSync } from 'node:child_process';
import assert from 'node:assert/strict';
import {
  ALLOWED_HOSTS,
  BUNDLED_PACKAGE,
  CASES,
  COVERS_HOST,
  ENDPOINTS,
  LOOKUPS,
  OTHER_ENTRY_POINTS,
  PLUGIN_DIR,
  PLUGIN_ID,
  assertCandidates,
  assertRejected,
  callEntry,
  engineOf,
  fetchCalls,
  isbnValid,
  loadPlugin,
  lookup,
  normal,
  ol,
  paramsOf,
} from '../support/open-library.js';
import { OFFLINE_ENV, requireCli } from '../support/sdk.js';

// Steps of the @plugin-open-library scenarios (task REF-301). Every step really drives the plugin
// through the plugin SDK's harness (see ../support/open-library.js for the plugin location, the
// build and the fixture inputs): with no plugin under plugins/org.golpo.openlibrary they fail with
// "Open Library plugin not found", which is why the scenarios are deferred (@wip @REF-3xx) until
// the plugin tasks make them pass (REF-308 removes the tags). Patterns are regular expressions
// because several texts hold quotes. Two scenarios are app-side (the disabled plugin, the
// threshold): their steps assert the plugin-boundary half and REF-308 adds the app-side half.

const cli = (args, options = {}) => spawnSync(process.execPath, [requireCli(), ...args], { encoding: 'utf8', ...options });
const text = (r) => `${r.stdout}${r.stderr}`;

// ---------------------------------------------------------------- shared setup

Given(/^the Open Library plugin is loaded on the harness$/, async function () {
  await loadPlugin(this);
});

// ---------------------------------------------------------------- package and permissions

When(/^the Open Library package is validated by the app and the SDK$/, function () {
  const s = ol(this);
  // The SDK's verdict on the manifest; the app's installer is represented by `verify`, which applies the
  // app's package rules to the bundled package (the Dart side is covered by REF-307's seeding test).
  s.validated = cli(['validate', PLUGIN_DIR]);
  s.verified = existsSync(BUNDLED_PACKAGE) ? cli(['verify', BUNDLED_PACKAGE]) : { status: -1, stdout: '', stderr: `${BUNDLED_PACKAGE} does not exist` };
});

Then(/^both accept the Open Library package as first-party with only the metadata capability$/, function () {
  const s = ol(this);
  assert.equal(s.validated.status, 0, `golpo-plugin validate:\n${text(s.validated)}`);
  assert.equal(s.verified.status, 0, `golpo-plugin verify of the bundled package:\n${text(s.verified)}`);
  assert.doesNotMatch(text(s.verified), /unsigned/i, 'the bundled package must be signed (first-party key)');
  const m = s.manifest;
  assert.equal(m.id, PLUGIN_ID);
  assert.deepEqual(m.capabilities, ['metadata']);
  assert.deepEqual([...m.permissions.network].sort(), [...ALLOWED_HOSTS].sort());
  assert.equal(m.permissions.secureStorage, false);
  assert.equal(m.permissions.signIn, undefined, 'no sign-in domains');
  assert.ok(!s.mock.members.some((x) => x.startsWith('secureStorage')), 'no secure-storage members are granted');
});

When(/^the host looks for Open Library among the plugins that can search or download$/, async function () {
  const s = ol(this);
  s.probes = {};
  // The host asks a plugin only for the entry points of its declared capabilities: a source-style call
  // must find nothing to call, whatever the bundle exports.
  for (const entry of ['search', 'getDownload', ...OTHER_ENTRY_POINTS.filter((e) => e !== 'search' && e !== 'getDownload')]) {
    await callEntry(this, entry, entry === 'search' ? [{ text: 'dracula' }, null] : []);
    s.probes[entry] = s.error?.fault?.reason;
  }
});

Then(/^Open Library is never offered and search and getDownload are never called$/, function () {
  const s = ol(this);
  assert.ok(!s.manifest.capabilities.includes('search'), 'no search capability');
  assert.ok(!s.manifest.capabilities.includes('source'), 'no source capability');
  assert.deepEqual(s.manifest.capabilities, ['metadata']);
  for (const [entry, reason] of Object.entries(s.probes)) assert.equal(reason, 'missing-entry-point', `${entry} must not exist`);
  assert.equal(fetchCalls(s).length, 0, 'no request was made');
});

// ---------------------------------------------------------------- bundled and enabled by default

When(/^the app is launched for the first time with the Open Library package bundled$/, function () {
  const s = ol(this);
  assert.ok(existsSync(BUNDLED_PACKAGE), `the bundled package ${BUNDLED_PACKAGE} does not exist (REF-307)`);
  s.verified = cli(['verify', BUNDLED_PACKAGE]);
});

Then(/^Open Library appears in Settings, Plugins as enabled and first-party$/, function () {
  const s = ol(this);
  assert.equal(s.verified.status, 0, `golpo-plugin verify:\n${text(s.verified)}`);
  assert.match(text(s.verified), /org\.golpo\.openlibrary/);
  assert.doesNotMatch(text(s.verified), /unsigned/i, 'signed, so the seeded plugin is first-party');
  assert.equal(s.manifest.id, PLUGIN_ID);
});

When(/^the user disables Open Library and imports a book$/, async function () {
  // Plugin-boundary half: the app calls only an enabled plugin, and the plugin never reaches out by
  // itself, so a plugin that is loaded but never called makes no request. REF-308 adds the app-side
  // half (disable in Settings, import a book, assert the library keeps the embedded metadata).
  const s = ol(this);
  await engineOf(s);
});

Then(/^no request is made to Open Library and the book keeps its embedded metadata$/, function () {
  const s = ol(this);
  assert.equal(fetchCalls(s).length, 0, 'loading the plugin made a request');
  assert.equal(s.mock.fetch?.requests.length ?? 0, 0, 'the transport saw no request');
  assert.ok(!s.mock.calls.some((c) => c.member.startsWith('storage.set')), 'the plugin stored nothing without a lookup');
});

// ---------------------------------------------------------------- lookup by ISBN

When(/^the host looks up ISBN (\S+) on Open Library$/, async function (isbn) {
  const s = ol(this);
  assert.ok(isbnValid(isbn), `${isbn} must have a correct check digit (the spec's 978-0-14-143984-2 does not)`);
  assert.equal(isbn, LOOKUPS.isbnMatch.isbn);
  await lookup(this, LOOKUPS.isbnMatch);
  s.expected = LOOKUPS.isbnMatch;
});

Then(/^the first Open Library candidate is that edition with confidence 1$/, function () {
  const s = ol(this);
  const candidates = assertCandidates(this);
  assert.ok(candidates.length >= 1, 'at least one candidate');
  const [first, ...rest] = candidates;
  assert.equal(first.confidence, 1);
  assert.equal(normal(first.title), normal(s.expected.title), 'the edition of the ISBN');
  assert.ok(rest.every((c) => c.confidence < 1), 'only the ISBN match has confidence 1');
  const digits = s.expected.isbn.replace(/-/g, '');
  const isbnRequests = s.lastRequests.filter((r) => ENDPOINTS.isbn.test(r.url));
  assert.ok(isbnRequests.length >= 1, `the ISBN endpoint was queried: ${s.lastRequests.map((r) => r.url).join(', ')}`);
  assert.ok(isbnRequests[0].url.includes(`/isbn/${digits}.json`), `the hyphens are removed: ${isbnRequests[0].url}`);
});

When(/^the Open Library lookup has an isbn with a bad checksum and a title$/, async function () {
  const q = LOOKUPS.badChecksum;
  assert.ok(!isbnValid(q.isbn), `${q.isbn} must have a wrong check digit`);
  assert.ok(q.title.length > 0);
  await lookup(this, q);
});

Then(/^the plugin ignores the isbn and searches Open Library by title and authors$/, function () {
  const s = ol(this);
  const candidates = assertCandidates(this);
  assert.ok(!s.lastRequests.some((r) => /\/isbn\//.test(r.url) || r.url.includes(s.query.isbn)), 'the bad isbn was never sent');
  const search = s.lastRequests.find((r) => ENDPOINTS.search.test(r.url));
  assert.ok(search, `a text search was made: ${s.lastRequests.map((r) => r.url).join(', ')}`);
  const params = Object.fromEntries(paramsOf(search.url));
  assert.equal(params.title, s.query.title);
  assert.equal(params.author, s.query.authors[0]);
  assert.ok(candidates.every((c) => c.confidence < 1), 'no candidate claims an ISBN match');
});

// ---------------------------------------------------------------- lookup by title and author

When(/^the host looks up "([^"]*)" by "([^"]*)" on Open Library$/, async function (title, author) {
  assert.deepEqual(LOOKUPS.ranked, { title, authors: [author] });
  await lookup(this, LOOKUPS.ranked);
});

Then(/^the Open Library candidates are ordered by confidence and the best exact title and author match is first$/, function () {
  const s = ol(this);
  const candidates = assertCandidates(this); // at most 10, descending confidence, each in 0..1
  assert.ok(candidates.length >= 2, 'the recorded search has several candidates');
  const [first] = candidates;
  assert.equal(normal(first.title), normal(s.query.title), 'the exact title is first');
  assert.ok(first.authors.some((a) => normal(a) === normal(s.query.authors[0])), `the exact author is first: ${first.authors}`);
  assert.equal(first.confidence, Math.max(...candidates.map((c) => c.confidence)));
  assert.ok(candidates.every((c) => c.confidence <= CASES.maxTextConfidence), `a text match never exceeds ${CASES.maxTextConfidence}`);
  const search = s.lastRequests.find((r) => ENDPOINTS.search.test(r.url));
  assert.ok(search, 'a text search was made');
  assert.equal(new URL(search.url).searchParams.get('limit'), String(CASES.maxCandidates));
});

When(/^the Open Library search finds nothing$/, async function () {
  await lookup(this, LOOKUPS.noResults);
});

Then(/^the Open Library lookup resolves with an empty candidate list$/, function () {
  const s = ol(this);
  assert.deepEqual(assertCandidates(this), []);
  assert.ok(s.lastRequests.some((r) => ENDPOINTS.search.test(r.url)), 'the search ran');
});

When(/^the same Open Library lookup runs twice against the same response$/, async function () {
  const s = ol(this);
  await lookup(this, LOOKUPS.ranked);
  s.first = assertCandidates(this);
  // Forget what the plugin cached, so the second answer is computed again from the same response.
  s.mock.storage.clear();
  await lookup(this, LOOKUPS.ranked);
  s.second = assertCandidates(this);
});

Then(/^both Open Library lookups return identical confidence values and order$/, function () {
  const s = ol(this);
  assert.ok(s.first.length > 0, 'candidates were returned');
  assert.deepEqual(
    s.second.map((c) => [c.id, c.confidence]),
    s.first.map((c) => [c.id, c.confidence]),
  );
  assert.deepEqual(s.second, s.first);
});

// ---------------------------------------------------------------- candidate fields and covers

When(/^the Open Library work's description is an object with a value field$/, async function () {
  await lookup(this, LOOKUPS.descriptionObject);
});

Then(/^the Open Library candidate's description is that text$/, function () {
  const candidates = assertCandidates(this);
  assert.ok(candidates.length >= 1, 'at least one candidate');
  assert.equal(candidates[0].description, CASES.descriptionObjectText);
});

When(/^an Open Library record lacks publisher and language$/, async function () {
  await lookup(this, LOOKUPS.sparse);
});

Then(/^the Open Library candidate omits those fields and is still returned$/, function () {
  const candidates = assertCandidates(this);
  assert.ok(candidates.length >= 1, 'the sparse record is still returned');
  const [c] = candidates;
  assert.ok(c.title.length > 0 && c.authors.length > 0, 'it keeps its title and authors');
  assert.ok(!('publisher' in c), `no publisher: ${JSON.stringify(c)}`);
  assert.ok(!('language' in c), `no language: ${JSON.stringify(c)}`);
});

When(/^an Open Library record has a cover id$/, async function () {
  await lookup(this, LOOKUPS.withCover);
});

Then(/^the Open Library candidate's coverUrl is an HTTPS URL on covers\.openlibrary\.org$/, function () {
  const s = ol(this);
  const candidates = assertCandidates(this);
  assert.ok(candidates.length >= 1, 'at least one candidate');
  const { coverUrl } = candidates[0];
  assert.match(coverUrl, /^https:\/\/covers\.openlibrary\.org\/b\/id\/\d+-L\.jpg$/, 'a large cover by cover id');
  assert.equal(new URL(coverUrl).hostname, COVERS_HOST);
  // The plugin only builds the address: the host downloads the image.
  for (const r of s.lastRequests) {
    assert.notEqual(new URL(r.url).hostname, COVERS_HOST, `the plugin fetched ${r.url}`);
    assert.notEqual(r.options.responseType, 'bytes', 'the plugin asked for image bytes');
  }
});

When(/^an Open Library record has no cover$/, async function () {
  await lookup(this, LOOKUPS.noCover);
});

Then(/^the Open Library candidate has no coverUrl$/, function () {
  const candidates = assertCandidates(this);
  assert.ok(candidates.length >= 1, 'the record is returned');
  for (const c of candidates) assert.ok(!('coverUrl' in c), `no coverUrl: ${JSON.stringify(c)}`);
});

// ---------------------------------------------------------------- query privacy

When(/^an Open Library lookup runs for a title and author$/, async function () {
  await lookup(this, { ...LOOKUPS.ranked, authors: [...LOOKUPS.ranked.authors, 'Second Author'] });
});

Then(/^the recorded Open Library request contains only those values as query parameters$/, function () {
  const s = ol(this);
  assertCandidates(this);
  assert.ok(s.lastRequests.length >= 1, 'a request was made');
  const allowedParams = ['title', 'author', 'isbn', ...CASES.technicalParams];
  for (const r of s.lastRequests) {
    const where = r.url;
    assert.ok([undefined, 'GET'].includes(r.options.method), `${where}: a plain GET`);
    assert.equal(r.options.body, undefined, `${where}: no body`);
    // Headers: nothing identifying. The host's own default User-Agent is not the plugin's to set.
    const names = Object.keys(r.options.headers ?? {}).map((h) => h.toLowerCase());
    for (const name of names) {
      const own = CASES.allowedHeaders.includes(name) || (name === 'user-agent' && /^Golpo\//.test(String(Object.entries(r.options.headers).find(([k]) => k.toLowerCase() === name)[1])));
      assert.ok(own, `${where}: header ${name} is not allowed`);
    }
    for (const [name, value] of paramsOf(r.url)) {
      assert.ok(allowedParams.includes(name), `${where}: parameter ${name} is not one of ${allowedParams.join(', ')}`);
      if (name === 'title') assert.equal(value, s.query.title);
      else if (name === 'author') assert.equal(value, s.query.authors[0], 'only the first author is sent');
      else assert.match(value, /^[\w.,]+$/, `${where}: technical parameter ${name}`);
    }
    assert.ok(!/golpo|device|uuid/i.test(decodeURIComponent(r.url)), `${where}: no other identifying value`);
  }
  assert.ok(!s.lastRequests.some((r) => paramsOf(r.url).some(([n]) => n === 'isbn')), 'no isbn was supplied, so none is sent');
});

// ---------------------------------------------------------------- rate limiting and error mapping

When(/^Open Library answers 429 with "Retry-After: (\d+)"$/, async function (seconds) {
  assert.equal(Number(seconds), CASES.retryAfterSeconds, 'the recorded 429 fixture says Retry-After: 120');
  await lookup(this, LOOKUPS.rateLimited);
});

When(/^Open Library answers 503$/, async function () {
  await lookup(this, LOOKUPS.serverError);
});

Then(/^the Open Library plugin rejects with "rate-limited" and retryAfterSeconds (\d+)$/, function (seconds) {
  assertRejected(this, 'rate-limited', undefined, { retryAfterSeconds: Number(seconds) });
  assert.equal(ol(this).result, undefined, 'no result');
});

Then(/^the Open Library plugin rejects with "([a-z-]+)" and no reason$/, function (code) {
  assertRejected(this, code);
  // `error.reason` falls back to the fault's own reason; what the plugin threw must carry none.
  assert.equal(ol(this).error.fault.thrown?.reason, undefined, 'the plugin set no reason');
  assert.equal(ol(this).result, undefined, 'no result');
});

Then(/^the Open Library plugin rejects with "([a-z-]+)" reason "([a-z-]+)"$/, function (code, reason) {
  assertRejected(this, code, reason);
  assert.equal(ol(this).result, undefined, 'no result');
});

// ---------------------------------------------------------------- offline behaviour and caching

When(/^the device is offline and nothing is cached for an Open Library lookup$/, async function () {
  await lookup(this, LOOKUPS.uncachedOffline);
});

Then(/^the book import still completes$/, function () {
  // Plugin-boundary half: the failure is a plain `network` error, not a fault, so the host does not count
  // it against the plugin and the import goes on with the embedded metadata. The app-side half (the
  // import itself) is REF-308's.
  const s = ol(this);
  assert.equal(s.error?.code, 'network', 'a network error, not a plugin fault');
  assert.equal(s.result, undefined);
});

When(/^the same Open Library lookup was answered 2 hours ago and the device is offline$/, async function () {
  const s = ol(this);
  await lookup(this, LOOKUPS.cached);
  s.cachedFirst = assertCandidates(this);
  assert.ok(s.cachedFirst.length > 0, 'the first answer has candidates');
  s.clock.advance(CASES.cacheAgeMs); // the recorded transport now fails offline
  await lookup(this, LOOKUPS.cached);
});

Then(/^the cached Open Library candidates are returned$/, function () {
  const s = ol(this);
  assert.deepEqual(assertCandidates(this), s.cachedFirst);
  const kept = Object.keys(s.mock.storage.snapshot());
  assert.ok(kept.length >= 1 && kept.length <= CASES.cacheMaxEntries, `the cache lives in plugin storage (${kept.length} entries)`);
});

// ---------------------------------------------------------------- recorded fixtures and the enrichment flow

When(/^the Open Library plugin tests run without network$/, function () {
  const s = ol(this);
  s.tests = cli(['test', '--conformance'], { cwd: s.dir, env: { ...process.env, ...OFFLINE_ENV } });
  s.fixtureFiles = readdirSync(join(s.dir, 'fixtures')).filter((f) => f.endsWith('.json'));
});

Then(/^all Open Library tests pass using fixtures$/, function () {
  const s = ol(this);
  assert.equal(s.tests.status, 0, `golpo-plugin test --conformance:\n${text(s.tests)}`);
  assert.doesNotMatch(text(s.tests), /unmatched|no fixture/i);
  assert.ok(s.fixtureFiles.length > 0, 'recorded fixtures exist');
  const entries = s.fixtureFiles.flatMap((f) => {
    const raw = readFileSync(join(s.dir, 'fixtures', f), 'utf8');
    assert.doesNotMatch(raw, /set-cookie|access_token|authorization/i, `${f} holds no cookie or token`);
    return JSON.parse(raw).fixtures;
  });
  // Fixtures for ISBN, text, empty, rate-limited and error responses.
  const urls = entries.map((e) => e.request.url);
  assert.ok(urls.some((u) => ENDPOINTS.isbn.test(u)), 'an ISBN fixture');
  assert.ok(urls.some((u) => ENDPOINTS.search.test(u)), 'a text fixture');
  const statuses = entries.map((e) => e.response?.status);
  for (const status of CASES.fixtureStatuses) assert.ok(statuses.includes(status), `a fixture answers ${status}`);
  assert.ok(
    entries.some((e) => ENDPOINTS.search.test(e.request.url) && e.response?.status === 200 && (e.response.body?.json?.numFound === 0 || e.response.body?.json?.docs?.length === 0)),
    'an empty search fixture',
  );
  assert.ok(entries.some((e) => e.failure), 'a transport failure (offline) fixture');
});

When(/^the best Open Library candidate has confidence below the host threshold$/, async function () {
  const s = ol(this);
  await lookup(this, LOOKUPS.weakMatch);
  s.weak = assertCandidates(this);
  assert.ok(s.weak.length >= 1, 'a weak candidate exists');
  assert.ok(s.weak[0].confidence < CASES.hostThreshold, `the best confidence ${s.weak[0].confidence} is below ${CASES.hostThreshold}`);
});

Then(/^the book is not changed until the user chooses an Open Library candidate$/, function () {
  // Plugin-boundary half: a lookup only offers candidates. It sent read-only requests, kept nothing but its
  // own cache and touched no host member that could change a book. The app-side half (the library record
  // stays as imported until a candidate is chosen) is REF-308's.
  const s = ol(this);
  assert.ok(s.weak[0].confidence < 1, 'a weak match is never claimed as certain');
  assert.ok(s.lastRequests.every((r) => [undefined, 'GET'].includes(r.options.method)), 'read-only requests');
  const members = new Set(s.mock.calls.map((c) => c.member));
  for (const m of members) assert.ok(m === 'fetch' || m.startsWith('storage.') || m.startsWith('log.'), `unexpected host member ${m}`);
});
