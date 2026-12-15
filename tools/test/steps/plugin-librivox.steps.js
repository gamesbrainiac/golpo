import { Given, When, Then } from '@cucumber/cucumber';
import { existsSync, readFileSync, readdirSync } from 'node:fs';
import { join } from 'node:path';
import { spawnSync } from 'node:child_process';
import assert from 'node:assert/strict';
import {
  ALLOWED_HOSTS,
  BUNDLED_PACKAGE,
  CASES,
  PLUGIN_DIR,
  assertRejected,
  assertResolved,
  callEntry,
  engineOf,
  fetchCalls,
  hostAllowed,
  loadPlugin,
  lv,
  search,
} from '../support/librivox.js';
import { OFFLINE_ENV, requireCli } from '../support/sdk.js';

// Steps of the @plugin-librivox scenarios (task REF-201). Every step really drives the plugin
// through the plugin SDK's harness (see ../support/librivox.js for the plugin location, the build
// and the fixture inputs): with no plugin under plugins/org.golpo.librivox they fail with
// "LibriVox plugin not found", which is why the scenarios are deferred (@wip @REF-2xx) until the
// plugin tasks make them pass (REF-210 removes the tags). Patterns are regular expressions
// because several texts hold braces and quotes.

const cli = (args, options = {}) => spawnSync(process.execPath, [requireCli(), ...args], { encoding: 'utf8', ...options });
const text = (r) => `${r.stdout}${r.stderr}`;
const MINUTE_MS = 60000;

// ---------------------------------------------------------------- shared setup

Given(/^the LibriVox plugin is loaded on the harness$/, async function () {
  await loadPlugin(this);
});

// ---------------------------------------------------------------- package and permissions

When(/^the package is validated by the app and by the SDK$/, function () {
  const s = lv(this);
  // The SDK's verdict on the manifest; the app's installer is represented by `verify`, which applies the
  // app's package rules to the bundled package (the Dart side is covered by REF-209's seeding test).
  s.validated = cli(['validate', PLUGIN_DIR]);
  s.verified = existsSync(BUNDLED_PACKAGE) ? cli(['verify', BUNDLED_PACKAGE]) : { status: -1, stdout: '', stderr: `${BUNDLED_PACKAGE} does not exist` };
});

Then(/^both accept it, with trust level first-party and no secure-storage access in the permission summary$/, function () {
  const s = lv(this);
  assert.equal(s.validated.status, 0, `golpo-plugin validate:\n${text(s.validated)}`);
  assert.equal(s.verified.status, 0, `golpo-plugin verify of the bundled package:\n${text(s.verified)}`);
  assert.doesNotMatch(text(s.verified), /unsigned/i, 'the bundled package must be signed (first-party key)');
  const m = s.manifest;
  assert.equal(m.id, 'org.golpo.librivox');
  assert.deepEqual([...m.capabilities].sort(), ['search', 'source']);
  assert.deepEqual([...m.permissions.network].sort(), [...ALLOWED_HOSTS].sort());
  assert.equal(m.permissions.secureStorage, false);
  assert.equal(s.mock.secureStorage, undefined, 'no secure-storage members are granted');
  assert.ok(!s.mock.members.some((x) => x.startsWith('secureStorage')));
});

When(/^a file URL on "([^"]+)" redirects to "([^"]+)"$/, async function (from, to) {
  const s = lv(this);
  assert.ok(CASES.redirectFrom.includes(`//${from}/`), `the recorded redirect fixture starts on ${from}`);
  s.redirectTo = new URL(to);
  s.redirected = await s.mock.fetch.fetch([CASES.redirectFrom, { method: 'GET' }]);
});

Then(/^the host's per-hop check accepts the redirect because "([^"]+)" is declared$/, function (pattern) {
  const s = lv(this);
  assert.ok(s.manifest.permissions.network.includes(pattern), `${pattern} is declared in permissions.network`);
  assert.ok(!s.manifest.permissions.network.includes('*.archive.org') || hostAllowed(s.redirectTo.hostname, [pattern]));
  assert.equal(s.redirected.status, 200);
  const hops = s.mock.fetch.requests.map((r) => new URL(r.url).hostname);
  assert.ok(hops.includes(s.redirectTo.hostname), `a hop reached ${s.redirectTo.hostname}; hops: ${hops.join(', ')}`);
  assert.equal(s.mock.fetch.unmatched.length, 0);
});

When(/^the plugin is loaded$/, async function () {
  const s = lv(this);
  await engineOf(s);
});

Then(/^the host offers no sign-in, credits or purchase options for it$/, async function () {
  const s = lv(this);
  const m = s.manifest;
  assert.ok(!m.capabilities.includes('account'), 'no account capability');
  assert.equal(m.permissions.signIn, undefined, 'no sign-in domains');
  assert.ok(!s.mock.members.some((x) => x.startsWith('auth.')), 'no host.auth members');
  for (const entry of ['signIn', 'signOut', 'getAccount', 'acquire']) {
    await callEntry(this, entry, []);
    assert.equal(s.error?.fault?.reason, 'missing-entry-point', `${entry} must not exist`);
  }
});

// ---------------------------------------------------------------- bundled and enabled by default

When(/^the app is launched for the first time$/, function () {
  const s = lv(this);
  assert.ok(existsSync(BUNDLED_PACKAGE), `the bundled package ${BUNDLED_PACKAGE} does not exist (REF-209)`);
  s.verified = cli(['verify', BUNDLED_PACKAGE]);
});

Then(/^LibriVox appears in Settings, Plugins as enabled and first-party$/, function () {
  const s = lv(this);
  assert.equal(s.verified.status, 0, `golpo-plugin verify:\n${text(s.verified)}`);
  assert.match(text(s.verified), /org\.golpo\.librivox/);
  assert.doesNotMatch(text(s.verified), /unsigned/i, 'signed, so the seeded plugin is first-party');
  assert.equal(s.manifest.id, 'org.golpo.librivox');
});

When(/^the user removes LibriVox and taps "Restore built-in plugins" while offline$/, function () {
  const s = lv(this);
  // Restoring reads only the package in the app bundle: verify it with every network route dead.
  assert.ok(existsSync(BUNDLED_PACKAGE), `the bundled package ${BUNDLED_PACKAGE} does not exist (REF-209)`);
  s.verified = cli(['verify', BUNDLED_PACKAGE], { env: { ...process.env, ...OFFLINE_ENV } });
});

Then(/^LibriVox is reinstalled from the app bundle and enabled$/, function () {
  const s = lv(this);
  assert.equal(s.verified.status, 0, `offline golpo-plugin verify:\n${text(s.verified)}`);
  assert.match(text(s.verified), /org\.golpo\.librivox/);
  assert.equal(fetchCalls(s).length, 0, 'restoring needs no network request');
});

// ---------------------------------------------------------------- search

When(/^the host searches "([^"]*)" by title$/, async function (title) {
  await search(this, { text: title });
});

When(/^the host searches with empty text and author "([^"]*)"$/, async function (author) {
  lv(this).author = author;
  await search(this, { text: '', author });
});

const decoded = (url) => decodeURIComponent(url.replace(/\+/g, ' '));

Then(/^it receives items for the matching LibriVox recordings, each with availability "free"$/, function () {
  const s = lv(this);
  const page = assertResolved(this);
  assert.ok(Array.isArray(page.items) && page.items.length > 0, 'at least one item');
  assert.ok(page.items.length <= CASES.pageSize, `at most ${CASES.pageSize} items per page`);
  for (const item of page.items) {
    assert.equal(typeof item.id, 'string');
    assert.ok(item.title && Array.isArray(item.authors), `item shape: ${JSON.stringify(item)}`);
    assert.equal(item.availability, 'free');
    if (item.coverUrl !== undefined) assert.match(item.coverUrl, /^https:\/\//);
    if (item.narrators !== undefined) assert.ok(Array.isArray(item.narrators));
  }
  assert.ok(page.items.some((i) => /dracula/i.test(i.title)), 'a matching recording');
  const [first] = fetchCalls(s);
  assert.ok(first, 'the catalogue was queried');
  assert.ok(Number(/[?&]limit=(\d+)/.exec(first.url)?.[1] ?? CASES.pageSize) <= CASES.pageSize, 'page size of at most 20');
});

Then(/^only recordings credited to that author are returned$/, function () {
  const s = lv(this);
  const page = assertResolved(this);
  assert.ok(page.items.length > 0, 'at least one item');
  for (const item of page.items) {
    assert.ok(item.authors.some((a) => a.includes('Stoker')), `${item.title} is credited to ${item.authors.join(', ')}`);
  }
  assert.ok(fetchCalls(s).some((c) => decoded(c.url).includes('Stoker')), 'the author reached the catalogue query');
});

When(/^the first page returned a nextPage token and the host requests it$/, async function () {
  const s = lv(this);
  await search(this, { text: CASES.pagedQuery });
  s.first = assertResolved(this);
  s.clock.advance(1000); // calls are spaced by 1 second (REF-205)
  assert.equal(typeof s.first.nextPage, 'string', 'the first page has a nextPage token');
  assert.ok(s.first.nextPage.length >= 1 && s.first.nextPage.length <= 512, 'opaque token of 1 to 512 characters');
  await search(this, { text: CASES.pagedQuery }, s.first.nextPage);
  s.second = assertResolved(this);
});

Then(/^the following results are returned without repeating items from the first page$/, function () {
  const s = lv(this);
  assert.ok(s.second.items.length > 0, 'the second page has items');
  assert.ok(s.second.items.length <= CASES.pageSize);
  const firstIds = new Set(s.first.items.map((i) => i.id));
  for (const item of s.second.items) assert.ok(!firstIds.has(item.id), `${item.id} repeats from the first page`);
  const urls = fetchCalls(s).map((c) => c.url);
  assert.equal(new Set(urls).size, urls.length, 'the second page is a different request');
});

// ---------------------------------------------------------------- empty and malformed responses

When(/^the catalogue answers that no audiobooks were found$/, async function () {
  await search(this, { text: CASES.noMatches });
});

Then(/^search resolves with an empty items list and no nextPage$/, function () {
  const page = assertResolved(this);
  assert.deepEqual(page.items, []);
  assert.ok(page.nextPage === undefined || page.nextPage === null, 'no nextPage');
});

When(/^one of ten records lacks a title$/, async function () {
  await search(this, { text: CASES.oneMalformed });
});

Then(/^nine items are returned and the drop is logged$/, function () {
  const s = lv(this);
  const page = assertResolved(this);
  assert.equal(page.items.length, 9);
  assert.ok(s.logs.some((e) => /drop|malformed|skip|invalid/i.test(e.message)), `a log entry names the drop: ${JSON.stringify(s.logs)}`);
});

When(/^the catalogue returns an HTML error page with status 200$/, async function () {
  await search(this, { text: CASES.htmlPage });
});

// ---------------------------------------------------------------- details

When(/^the host requests details for a recording with 12 sections$/, async function () {
  await callEntry(this, 'getDetails', [CASES.details12]);
});

Then(/^it receives 12 chapters with titles and durations and the plain-text description$/, function () {
  const d = assertResolved(this);
  assert.equal(d.id, CASES.details12);
  assert.equal(d.chapters.length, CASES.sections);
  for (const c of d.chapters) {
    assert.ok(typeof c.title === 'string' && c.title.length > 0, 'chapter title');
    assert.ok(Number.isInteger(c.durationSeconds) && c.durationSeconds >= 0, 'chapter duration');
  }
  assert.ok(typeof d.description === 'string' && d.description.length > 0, 'a description');
  assert.doesNotMatch(d.description, /<\/?[a-z][^>]*>|&[a-z]+;|&#\d+;/i, 'plain text: no markup or entities');
  assert.equal(typeof d.language, 'string');
  assert.deepEqual(d.acquireMethods, ['free']);
  assert.equal(d.availability, 'free');
  if (d.releaseDate !== undefined) assert.match(d.releaseDate, /^\d{4}(-\d{2}(-\d{2})?)?$/);
});

When(/^the id no longer exists in the catalogue$/, async function () {
  await callEntry(this, 'getDetails', [CASES.unknownRecording]);
});

When(/^details are returned for a recording$/, async function () {
  await callEntry(this, 'getDetails', [CASES.details12]);
});

Then(/^the description ends with a line naming the readers, the public-domain notice and the LibriVox page link$/, function () {
  const d = assertResolved(this);
  assert.ok(Array.isArray(d.narrators) && d.narrators.length > 0, 'the readers are named in narrators');
  const last = d.description.trimEnd().split('\n').pop();
  assert.match(last, /public domain/i, `last line: ${last}`);
  assert.match(last, /volunteer/i, `last line: ${last}`);
  for (const reader of d.narrators) assert.ok(last.includes(reader), `last line names ${reader}: ${last}`);
  assert.match(last, /https:\/\/librivox\.org\/\S+/, `last line links the LibriVox page: ${last}`);
});

// ---------------------------------------------------------------- downloads

When(/^the host requests the download for a 12-section recording$/, async function () {
  await callEntry(this, 'getDownload', [CASES.download12]);
});

Then(/^it receives 12 ordered file entries with sizes and 12 chapter titles and no content key$/, async function () {
  const s = lv(this);
  const dl = assertResolved(this);
  assert.equal(dl.files.length, CASES.sections);
  for (const f of dl.files) {
    const url = new URL(f.url);
    assert.equal(url.protocol, 'https:');
    assert.ok(hostAllowed(url.hostname), `${f.url} is on a declared archive domain`);
    assert.equal(f.mimeType, 'audio/mpeg');
    assert.ok(Number.isInteger(f.sizeBytes) && f.sizeBytes > 0, `size of ${f.url}`);
  }
  assert.equal(new Set(dl.files.map((f) => f.url)).size, dl.files.length, 'no two files share a URL');
  assert.equal(dl.chapters.length, CASES.sections);
  assert.ok(dl.chapters.every((c) => typeof c.title === 'string' && c.title.length > 0));
  assert.ok(!('contentKey' in dl) || dl.contentKey == null, 'no content key');
  // The files come in chapter order: the chapter titles equal the recording's sections, in order.
  await callEntry(this, 'getDetails', [CASES.download12]);
  assert.deepEqual(
    dl.chapters.map((c) => c.title),
    assertResolved(this).chapters.map((c) => c.title),
  );
  s.mock.assertNoUnmatched();
});

When(/^the archive lists no size for one section$/, async function () {
  await callEntry(this, 'getDownload', [CASES.downloadNoSize]);
});

Then(/^the plugin omits that file's sizeBytes and logs a warning rather than inventing a value$/, function () {
  const s = lv(this);
  const dl = assertResolved(this);
  const unsized = dl.files.filter((f) => f.sizeBytes === undefined || f.sizeBytes === null);
  assert.equal(unsized.length, 1, 'exactly one file has no sizeBytes');
  assert.ok(!('sizeBytes' in unsized[0]) || unsized[0].sizeBytes === undefined, 'sizeBytes is omitted, not zero or guessed');
  assert.ok(dl.files.filter((f) => f !== unsized[0]).every((f) => Number.isInteger(f.sizeBytes) && f.sizeBytes > 0));
  assert.ok(s.logs.some((e) => e.level === 'warn'), `a warning is logged: ${JSON.stringify(s.logs)}`);
});

When(/^a section's audio file cannot be found in the archive metadata$/, async function () {
  await callEntry(this, 'getDownload', [CASES.downloadMissingSection]);
});

// ---------------------------------------------------------------- rejections, rate limiting, errors

When(/^the catalogue answers 429 with "Retry-After: (\d+)"$/, async function (seconds) {
  assert.equal(Number(seconds), CASES.retryAfterSeconds, 'the recorded 429 fixture says Retry-After: 30');
  await search(this, { text: CASES.rateLimited });
});

When(/^the catalogue answers 500$/, async function () {
  await search(this, { text: CASES.serverError });
});

Then(/^the plugin rejects with "([^"]+)" reason "([^"]+)"(?: instead of returning a partial descriptor)?$/, function (code, reason) {
  assertRejected(this, code, reason);
  assert.equal(lv(this).result, undefined, 'no partial result');
});

Then(/^the plugin rejects with "rate-limited" and retryAfterSeconds (\d+)$/, function (seconds) {
  assertRejected(this, 'rate-limited', undefined, { retryAfterSeconds: Number(seconds) });
});

Then(/^the plugin rejects with "([^"]+)" and no reason(?: instead of returning a partial descriptor)?$/, function (code) {
  assertRejected(this, code);
  // `error.reason` falls back to the fault's own reason; what the plugin threw must carry none.
  assert.equal(lv(this).error.fault.thrown?.reason, undefined, 'the plugin set no reason');
  assert.equal(lv(this).result, undefined, 'no partial result');
});

Then(/^the rejection message names the incomplete recording$/, function () {
  assert.match(lv(this).error.fault.message, /incomplete recording/);
});

When(/^the host issues two searches in quick succession$/, async function () {
  // The sandbox has no timers and the mock clock stands still, so the second search arrives at the same instant.
  const s = lv(this);
  const [a, b] = CASES.burst;
  await search(this, { text: a });
  assertResolved(this);
  s.requestsAfterFirst = fetchCalls(s).length;
  await search(this, { text: b });
});

Then(/^the second search rejects with "rate-limited" and retryAfterSeconds (\d+) and sends no request$/, function (seconds) {
  const s = lv(this);
  assertRejected(this, 'rate-limited', undefined, { retryAfterSeconds: Number(seconds) });
  assert.equal(fetchCalls(s).length, s.requestsAfterFirst, 'no request reached the catalogue for the second search');
});

When(/^the device is offline and the same search ran 5 minutes ago$/, async function () {
  const s = lv(this);
  await search(this, { text: CASES.cachedSearch });
  s.cachedFirst = assertResolved(this);
  s.clock.advance(5 * MINUTE_MS);
  await search(this, { text: CASES.cachedSearch }); // the recorded transport would now fail offline
});

Then(/^the cached results are returned$/, function () {
  const s = lv(this);
  assert.deepEqual(assertResolved(this), s.cachedFirst);
  assert.equal(fetchCalls(s).length, 1, 'the repeat search was answered from the cache, without a request');
});

When(/^the device is offline and there is no cached result$/, async function () {
  await search(this, { text: CASES.uncachedOffline });
});

// ---------------------------------------------------------------- recorded fixtures

When(/^the plugin tests run on a machine without network$/, function () {
  const s = lv(this);
  s.tests = cli(['test', '--conformance'], { cwd: s.dir, env: { ...process.env, ...OFFLINE_ENV } });
  s.fixtureFiles = readdirSync(join(s.dir, 'fixtures')).filter((f) => f.endsWith('.json'));
});

Then(/^all pass using fixtures only$/, function () {
  const s = lv(this);
  assert.equal(s.tests.status, 0, `golpo-plugin test --conformance:\n${text(s.tests)}`);
  assert.doesNotMatch(text(s.tests), /unmatched|no fixture/i);
  assert.ok(s.fixtureFiles.length > 0, 'recorded fixtures exist');
  for (const f of s.fixtureFiles) {
    assert.doesNotMatch(readFileSync(join(s.dir, 'fixtures', f), 'utf8'), /set-cookie|access_token|authorization/i, `${f} holds no cookie or token`);
  }
});
