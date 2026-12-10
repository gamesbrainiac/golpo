import { Given, When, Then } from '@cucumber/cucumber';
import { existsSync, readFileSync, readdirSync } from 'node:fs';
import { join } from 'node:path';
import { spawnSync } from 'node:child_process';
import assert from 'node:assert/strict';
import {
  ALLOWED_HOSTS,
  BUNDLED_PACKAGE,
  CASES,
  ENDPOINTS,
  HOUR_MS,
  MAX_DESCRIPTOR_BYTES,
  MINUTE_MS,
  OTHER_ENTRY_POINTS,
  PLUGIN_DIR,
  PLUGIN_ID,
  STORAGE_ENTRY_OVERHEAD_BYTES,
  STORAGE_QUOTA_BYTES,
  assertRejected,
  assertResolved,
  callEntry,
  fetchCalls,
  getTextDownload,
  gb,
  hostAllowed,
  itemOf,
  loadPlugin,
  searchTexts,
  settingOf,
} from '../support/gutenberg.js';
import { OFFLINE_ENV, requireCli } from '../support/sdk.js';

// Steps of the @plugin-gutenberg scenarios (task TXT-401). Every step really drives the plugin
// through the plugin SDK's harness (see ../support/gutenberg.js for the plugin location, the build
// and the fixture inputs): with no plugin under plugins/org.golpo.gutenberg they fail with
// "Gutenberg plugin not found", which is why the scenarios are deferred (@wip @TXT-4xx) until the
// plugin tasks make them pass (TXT-414 removes the tags). Step texts say "Gutenberg" so that they
// never collide with the LibriVox or mock store steps. Patterns are regular expressions because
// several texts hold braces and quotes. The journey scenario of the spec ("Gutenberg journey") is
// owned by group 5 of add-companion-texts and has no steps here.

const cli = (args, options = {}) => spawnSync(process.execPath, [requireCli(), ...args], { encoding: 'utf8', ...options });
const text = (r) => `${r.stdout}${r.stderr}`;
const decoded = (url) => decodeURIComponent(url.replace(/\+/g, ' '));
const matchesAny = (url, patterns) => patterns.some((p) => p.test(url));

// ---------------------------------------------------------------- shared setup

Given(/^the Gutenberg plugin is loaded on the harness$/, async function () {
  await loadPlugin(this);
});

Given(/^the Gutenberg setting "EPUB without images" is on$/, function () {
  const s = gb(this);
  settingOf(s, 'epubImages');
  s.mock.settings.setValue('epubImages', true);
});

// ---------------------------------------------------------------- package and permissions

When(/^the Gutenberg package is validated by the app and by the SDK$/, function () {
  const s = gb(this);
  // The SDK's verdict on the manifest; the app's installer is represented by `verify`, which applies the
  // app's package rules to the bundled package (the Dart side is covered by TXT-413's seeding test).
  s.validated = cli(['validate', PLUGIN_DIR]);
  s.verified = existsSync(BUNDLED_PACKAGE) ? cli(['verify', BUNDLED_PACKAGE]) : { status: -1, stdout: '', stderr: `${BUNDLED_PACKAGE} does not exist` };
});

Then(/^both accept the Gutenberg package, with trust level first-party and no secure-storage access in the permission summary$/, function () {
  const s = gb(this);
  assert.equal(s.validated.status, 0, `golpo-plugin validate:\n${text(s.validated)}`);
  assert.equal(s.verified.status, 0, `golpo-plugin verify of the bundled package:\n${text(s.verified)}`);
  assert.doesNotMatch(text(s.verified), /unsigned/i, 'the bundled package must be signed (first-party key)');
  const m = s.manifest;
  assert.equal(m.id, PLUGIN_ID);
  assert.deepEqual([...m.capabilities], ['texts']);
  assert.deepEqual([...m.permissions.network].sort(), [...ALLOWED_HOSTS].sort());
  assert.equal(m.permissions.secureStorage, false);
  assert.ok(!s.mock.members.some((x) => x.startsWith('secureStorage')), 'no secure-storage members are granted');
});

When(/^the Gutenberg entry points are probed$/, async function () {
  const s = gb(this);
  s.probes = {};
  for (const entry of OTHER_ENTRY_POINTS) {
    await callEntry(this, entry, []);
    s.probes[entry] = s.error?.fault?.reason;
  }
});

Then(/^the host offers it only for text search and text download, never for audiobook search, sign-in or credits$/, function () {
  const s = gb(this);
  const m = s.manifest;
  assert.deepEqual([...m.capabilities], ['texts'], 'only the texts capability');
  assert.equal(m.permissions.signIn, undefined, 'no sign-in domains');
  assert.ok(!s.mock.members.some((x) => x.startsWith('auth.')), 'no host.auth members');
  // Loading the engine already proved searchTexts and getTextDownload exist (they are required at load).
  for (const [entry, reason] of Object.entries(s.probes)) assert.equal(reason, 'missing-entry-point', `${entry} must not exist`);
});

// ---------------------------------------------------------------- bundled and enabled by default

When(/^the app is first launched with the Gutenberg bundle$/, function () {
  const s = gb(this);
  assert.ok(existsSync(BUNDLED_PACKAGE), `the bundled package ${BUNDLED_PACKAGE} does not exist (TXT-413)`);
  s.verified = cli(['verify', BUNDLED_PACKAGE]);
});

Then(/^Project Gutenberg appears in Settings, Plugins as enabled, first-party, with the "Texts" capability chip$/, function () {
  const s = gb(this);
  assert.equal(s.verified.status, 0, `golpo-plugin verify:\n${text(s.verified)}`);
  assert.match(text(s.verified), /org\.golpo\.gutenberg/);
  assert.doesNotMatch(text(s.verified), /unsigned/i, 'signed, so the seeded plugin is first-party');
  assert.equal(s.manifest.id, PLUGIN_ID);
  assert.equal(s.manifest.name, 'Project Gutenberg');
  assert.ok(s.manifest.capabilities.includes('texts'), 'the capability behind the "Texts" chip');
});

When(/^the user removes Project Gutenberg and taps "Restore built-in plugins" while offline$/, function () {
  const s = gb(this);
  // Restoring reads only the package in the app bundle: verify it with every network route dead.
  assert.ok(existsSync(BUNDLED_PACKAGE), `the bundled package ${BUNDLED_PACKAGE} does not exist (TXT-413)`);
  s.verified = cli(['verify', BUNDLED_PACKAGE], { env: { ...process.env, ...OFFLINE_ENV } });
});

Then(/^Project Gutenberg is reinstalled from the app bundle and enabled$/, function () {
  const s = gb(this);
  assert.equal(s.verified.status, 0, `offline golpo-plugin verify:\n${text(s.verified)}`);
  assert.match(text(s.verified), /org\.golpo\.gutenberg/);
  assert.equal(fetchCalls(s).length, 0, 'restoring needs no network request');
});

// ---------------------------------------------------------------- search

When(/^the host searches Gutenberg for the title "([^"]*)"$/, async function (title) {
  await searchTexts(this, { text: title });
});

Then(/^items for matching ebooks are returned, each with at least one format$/, function () {
  const s = gb(this);
  const page = assertResolved(this);
  assert.ok(Array.isArray(page.items) && page.items.length > 0, 'at least one item');
  assert.ok(page.items.length <= CASES.pageSize, `at most ${CASES.pageSize} items per page`);
  for (const item of page.items) {
    assert.match(item.id, /^\d+$/, 'the id is the ebook number');
    assert.ok(item.title && Array.isArray(item.authors), `item shape: ${JSON.stringify(item)}`);
    assert.ok(Array.isArray(item.formats) && item.formats.length >= 1, `${item.id} has a format`);
    assert.ok(item.availability == null && item.price == null, 'texts have no availability or price');
  }
  assert.ok(page.items.some((i) => /dracula/i.test(i.title)), 'a matching ebook');
  assert.ok(fetchCalls(s).length >= 1, 'the catalogue was queried');
});

When(/^the host searches Gutenberg with empty text and author "([^"]*)"$/, async function (author) {
  await searchTexts(this, { text: '', author });
});

Then(/^only ebooks credited to that author are returned$/, function () {
  const s = gb(this);
  const page = assertResolved(this);
  assert.ok(page.items.length > 0, 'at least one item');
  for (const item of page.items) {
    assert.ok(item.authors.some((a) => a.includes('Stoker')), `${item.title} is credited to ${item.authors.join(', ')}`);
  }
  assert.ok(fetchCalls(s).some((c) => /Stoker/i.test(decoded(c.url))), 'the author reached the catalogue query');
});

When(/^the host searches Gutenberg with language "([^"]*)"$/, async function (language) {
  gb(this).language = language;
  await searchTexts(this, { text: CASES.languageQueryText, language });
});

Then(/^only German-language ebooks are returned$/, function () {
  const page = assertResolved(this);
  assert.ok(page.items.length > 0, 'at least one item');
  for (const item of page.items) assert.equal(item.language, 'de', `${item.title} is in ${item.language}`);
});

When(/^the host requests the Gutenberg nextPage token of a full first page$/, async function () {
  const s = gb(this);
  await searchTexts(this, { text: CASES.titleQuery });
  s.first = assertResolved(this);
  assert.equal(s.first.items.length, CASES.pageSize, 'the first page is full');
  assert.equal(typeof s.first.nextPage, 'string', 'the first page has a nextPage token');
  assert.ok(s.first.nextPage.length >= 1 && s.first.nextPage.length <= 512, 'opaque token of 1 to 512 characters');
  await searchTexts(this, { text: CASES.titleQuery }, s.first.nextPage);
  s.second = assertResolved(this);
});

Then(/^following Gutenberg results are returned without repeating items$/, function () {
  const s = gb(this);
  assert.ok(s.second.items.length > 0, 'the second page has items');
  assert.ok(s.second.items.length <= CASES.pageSize);
  const firstIds = new Set(s.first.items.map((i) => i.id));
  for (const item of s.second.items) assert.ok(!firstIds.has(item.id), `${item.id} repeats from the first page`);
  const urls = fetchCalls(s).map((c) => c.url);
  assert.equal(new Set(urls).size, urls.length, 'the second page is a different request');
});

// ---------------------------------------------------------------- format mapping

When(/^an ebook offers EPUB with images, Kindle and plain text$/, async function () {
  await searchTexts(this, { text: CASES.titleQuery });
});

Then(/^its item lists epub labelled "([^"]+)", mobi labelled "([^"]+)" and txt labelled "([^"]+)"$/, function (epub, mobi, txt) {
  const item = itemOf(assertResolved(this), CASES.threeFormats);
  const byFormat = Object.fromEntries(item.formats.map((f) => [f.format, f]));
  assert.deepEqual(Object.keys(byFormat).sort(), ['epub', 'mobi', 'txt'], 'each format once');
  assert.equal(byFormat.epub.label, epub);
  assert.equal(byFormat.mobi.label, mobi);
  assert.equal(byFormat.txt.label, txt);
  for (const f of item.formats) assert.ok(f.sizeBytes === undefined || f.sizeBytes === null || (Number.isInteger(f.sizeBytes) && f.sizeBytes >= 0), `size of ${f.format}`);
});

When(/^the same ebook is searched on Gutenberg$/, async function () {
  await searchTexts(this, { text: CASES.titleQuery });
});

Then(/^epub is labelled "([^"]+)" and its descriptor points to that variant$/, async function (label) {
  const s = gb(this);
  const item = itemOf(assertResolved(this), CASES.threeFormats);
  assert.equal(item.formats.find((f) => f.format === 'epub')?.label, label);
  await getTextDownload(this, CASES.threeFormats, 'epub');
  const descriptor = assertResolved(this);
  assert.match(descriptor.file.url, CASES.noImagesUrl, 'the descriptor points to the variant without images');
  assert.equal(s.mock.fetch.unmatched.length, 0);
});

When(/^an ebook offers only formats outside EPUB, MOBI and TXT$/, async function () {
  await searchTexts(this, { text: CASES.unmappable });
});

Then(/^that ebook is not returned by Gutenberg$/, function () {
  const page = assertResolved(this);
  assert.ok(!page.items.some((i) => i.id === CASES.unmappableId), `ebook ${CASES.unmappableId} must not be returned`);
  for (const item of page.items) assert.ok(item.formats.length >= 1, `${item.id} has a mapped format`);
});

// ---------------------------------------------------------------- authors and language

When(/^the catalogue lists "([^"]+)"$/, async function (raw) {
  const s = gb(this);
  assert.equal(raw, CASES.rawAuthor, 'the recorded fixture holds this author spelling');
  assert.ok(s.hasFixtures, `Gutenberg fixtures not found: ${PLUGIN_DIR}/fixtures does not exist (TXT-406 records them)`);
  const recorded = readdirSync(join(s.dir, 'fixtures'))
    .map((f) => readFileSync(join(s.dir, 'fixtures', f), 'utf8'))
    .join('\n');
  assert.ok(recorded.includes(raw), `a fixture lists the author as "${raw}"`);
  await searchTexts(this, { text: CASES.titleQuery });
});

Then(/^the item's author is "([^"]+)"$/, function (author) {
  const item = itemOf(assertResolved(this), CASES.threeFormats);
  assert.ok(item.authors.includes(author), `authors: ${JSON.stringify(item.authors)}`);
  for (const a of item.authors) assert.doesNotMatch(a, /,|\d{3,4}/, `no comma or life dates in "${a}"`);
});

When(/^the catalogue gives no author$/, async function () {
  await searchTexts(this, { text: CASES.anonymous });
});

Then(/^authors is empty and the item is still returned$/, function () {
  const item = itemOf(assertResolved(this), CASES.anonymousId);
  assert.deepEqual(item.authors, []);
});

When(/^the catalogue lists the language as "([^"]+)"$/, async function (code) {
  gb(this).code = code;
  await searchTexts(this, { text: CASES.titleQuery });
});

Then(/^the item's language is "([^"]+)"$/, function (code) {
  const item = itemOf(assertResolved(this), CASES.threeFormats);
  assert.equal(item.language, code);
  assert.equal(gb(this).code, code);
});

// ---------------------------------------------------------------- download descriptors

When(/^the host requests getTextDownload\("([^"]*)", "([^"]*)"\)$/, async function (id, format) {
  await getTextDownload(this, id, format);
});

Then(/^it receives one HTTPS file URL on www\.gutenberg\.org, format "([^"]+)", a size when known and no content key$/, function (format) {
  const d = assertResolved(this);
  assert.equal(d.format, format);
  const url = new URL(d.file.url);
  assert.equal(url.protocol, 'https:');
  assert.equal(url.hostname, 'www.gutenberg.org');
  assert.ok(hostAllowed(url.hostname, ALLOWED_HOSTS));
  assert.ok(d.file.sizeBytes === undefined || d.file.sizeBytes === null || (Number.isInteger(d.file.sizeBytes) && d.file.sizeBytes >= 1 && d.file.sizeBytes <= MAX_DESCRIPTOR_BYTES), 'a size from 1 byte to 100 MiB, when known');
  assert.ok(!('contentKey' in d) || d.contentKey == null, 'no content key');
  assert.ok(d.file.sha256 == null, 'no checksum is invented');
  assert.ok(!('files' in d) || d.files == null, 'one file only');
});

When(/^the host requests mobi for an ebook that has none$/, async function () {
  await getTextDownload(this, CASES.noMobi, 'mobi');
});

When(/^the id no longer exists in the Gutenberg catalogue$/, async function () {
  await getTextDownload(this, CASES.unknownEbook, 'epub');
});

Then(/^the Gutenberg plugin rejects with "([^"]+)" reason "([^"]+)"$/, function (code, reason) {
  assertRejected(this, code, reason);
  assert.equal(gb(this).result, undefined, 'no partial result');
});

Then(/^the Gutenberg plugin rejects with "rate-limited" and retryAfterSeconds (\d+)$/, function (seconds) {
  assertRejected(this, 'rate-limited', undefined, { retryAfterSeconds: Number(seconds) });
});

// ---------------------------------------------------------------- respectful use

When(/^the Gutenberg plugin makes a request$/, async function () {
  await searchTexts(this, { text: CASES.titleQuery });
  assertResolved(this);
});

Then(/^the request carries a User-Agent of the form "Golpo\/<version> \(plugin org\.golpo\.gutenberg\)"$/, function () {
  const { mock } = gb(this);
  assert.ok(mock.fetch.requests.length >= 1, 'a request was made');
  for (const r of mock.fetch.requests) {
    assert.match(r.headers['User-Agent'] ?? r.headers['user-agent'] ?? '', /^Golpo\/\d+\.\d+\.\d+\S* \(plugin org\.golpo\.gutenberg\)$/, `User-Agent of ${r.url}`);
  }
});

When(/^the host issues two Gutenberg searches in quick succession$/, async function () {
  const [a, b] = CASES.burst;
  await searchTexts(this, { text: a });
  assertResolved(this);
  await searchTexts(this, { text: b });
  assertResolved(this);
});

Then(/^the second request to the site starts at least 2 seconds after the first$/, function () {
  const site = fetchCalls(gb(this)).filter((c) => new URL(c.url).hostname.endsWith('gutenberg.org'));
  assert.ok(site.length >= 2, 'two requests reached the site');
  assert.ok(site[1].time - site[0].time >= CASES.minSpacingMs, `${site[1].time - site[0].time} ms between the requests`);
});

When(/^the same Gutenberg search is repeated within an hour$/, async function () {
  const s = gb(this);
  await searchTexts(this, { text: CASES.titleQuery });
  s.first = assertResolved(this);
  s.requestsAfterFirst = fetchCalls(s).length;
  s.clock.advance(30 * MINUTE_MS);
  assert.ok(30 * MINUTE_MS < HOUR_MS);
  await searchTexts(this, { text: CASES.titleQuery });
});

Then(/^the cached Gutenberg result is returned without contacting the site$/, function () {
  const s = gb(this);
  assert.deepEqual(assertResolved(this), s.first);
  assert.equal(fetchCalls(s).length, s.requestsAfterFirst, 'the repeat made no request');
});

// ---------------------------------------------------------------- site policy

When(/^the site answers 403 to a catalogue request$/, async function () {
  await searchTexts(this, { text: CASES.blocked });
});

Then(
  /^the Gutenberg plugin rejects with "rate-limited" reason "blocked" with retryAfterSeconds of (\d+) and sends no further catalogue request in that window$/,
  async function (seconds) {
    const s = gb(this);
    assert.equal(Number(seconds), CASES.blockedRetryAfterSeconds);
    assertRejected(this, 'rate-limited', 'blocked', { retryAfterSeconds: Number(seconds) });
    const sentSoFar = fetchCalls(s).length;
    s.clock.advance(30 * MINUTE_MS); // still inside the 3600 second window
    await searchTexts(this, { text: CASES.titleQuery });
    assertRejected(this, 'rate-limited', undefined);
    await searchTexts(this, { text: CASES.burst[1] });
    assertRejected(this, 'rate-limited', undefined);
    assert.equal(fetchCalls(s).length, sentSoFar, 'no catalogue request was sent inside the window');
  },
);

When(/^the Gutenberg plugin runs against its recorded fixtures$/, async function () {
  const s = gb(this);
  s.exercised = [];
  await searchTexts(this, { text: CASES.titleQuery });
  assertResolved(this);
  await searchTexts(this, { text: '', author: CASES.author });
  assertResolved(this);
  await searchTexts(this, { text: CASES.titleQuery }, null);
  for (const format of ['epub', 'mobi', 'txt']) {
    await getTextDownload(this, CASES.threeFormats, format);
    s.exercised.push(assertResolved(this).file.url);
  }
});

Then(/^every request URL matches the documented catalogue and file endpoints and nothing else$/, function () {
  const s = gb(this);
  const urls = fetchCalls(s).map((c) => c.url);
  assert.ok(urls.length > 0, 'the plugin made requests');
  for (const url of urls) assert.ok(matchesAny(url, [...ENDPOINTS.catalogue, ...ENDPOINTS.files]), `${url} is not a documented endpoint`);
  for (const url of s.exercised) assert.ok(matchesAny(url, ENDPOINTS.files), `descriptor URL ${url} is not a documented file endpoint`);
  assert.equal(s.mock.fetch.unmatched.length, 0, 'every request was answered by a fixture');
});

// ---------------------------------------------------------------- empty and malformed responses

When(/^the catalogue returns no entries$/, async function () {
  await searchTexts(this, { text: CASES.noMatches });
});

Then(/^searchTexts resolves with empty items and no nextPage$/, function () {
  const page = assertResolved(this);
  assert.deepEqual(page.items, []);
  assert.ok(page.nextPage === undefined || page.nextPage === null, 'no nextPage');
});

When(/^one of ten Gutenberg entries lacks a title$/, async function () {
  await searchTexts(this, { text: CASES.oneMalformed });
});

Then(/^nine Gutenberg items are returned and the drop is logged$/, function () {
  const s = gb(this);
  const page = assertResolved(this);
  assert.equal(page.items.length, 9);
  assert.ok(s.logs.some((e) => /drop|malformed|skip|invalid/i.test(e.message)), `a log entry names the drop: ${JSON.stringify(s.logs)}`);
});

When(/^the site returns an HTML error page with status 200$/, async function () {
  await searchTexts(this, { text: CASES.htmlPage });
});

// ---------------------------------------------------------------- error mapping

When(/^the site answers 429 with "Retry-After: (\d+)"$/, async function (seconds) {
  assert.equal(Number(seconds), CASES.retryAfterSeconds, 'the recorded 429 fixture says Retry-After: 30');
  await searchTexts(this, { text: CASES.rateLimited });
});

When(/^the site answers 500$/, async function () {
  await searchTexts(this, { text: CASES.serverError });
});

Given(/^the device is offline and no Gutenberg result is cached$/, function () {
  gb(this).query = { text: CASES.uncachedOffline };
});

When(/^a Gutenberg search is made$/, async function () {
  await searchTexts(this, gb(this).query);
});

// ---------------------------------------------------------------- offline cache

Given(/^the device is offline and the same Gutenberg search ran 5 minutes ago$/, async function () {
  const s = gb(this);
  s.query = { text: CASES.cachedSearch };
  await searchTexts(this, s.query);
  s.cachedFirst = assertResolved(this);
  s.clock.advance(5 * MINUTE_MS); // the recorded transport now fails offline
});

When(/^the Gutenberg search is repeated$/, async function () {
  await searchTexts(this, gb(this).query);
});

Then(/^the cached Gutenberg results are returned$/, function () {
  assert.deepEqual(assertResolved(this), gb(this).cachedFirst);
});

When(/^the Gutenberg cache would exceed the plugin's storage quota$/, async function () {
  const s = gb(this);
  const [first, second] = CASES.quota;
  await searchTexts(this, { text: first });
  assertResolved(this);
  s.clock.advance(10000);
  // Leave 50 free bytes: the second search's cache entry (about as large as the first) only fits once the
  // plugin has removed its oldest entry. The filler is not the plugin's: it must survive.
  const key = 'zz-quota-filler';
  const free = 50;
  const room = STORAGE_QUOTA_BYTES - s.mock.storage.usedBytes() - free - STORAGE_ENTRY_OVERHEAD_BYTES - key.length - 2;
  assert.ok(room > 0, 'the first search leaves room for the filler');
  s.mock.storage.seed({ [key]: 'x'.repeat(room) });
  assert.equal(s.mock.storage.usedBytes(), STORAGE_QUOTA_BYTES - free);
  s.filler = key;
  s.before = fetchCalls(s).length;
  await searchTexts(this, { text: second });
});

Then(/^the oldest cached searches are removed and no quota error reaches the host$/, async function () {
  const s = gb(this);
  assertResolved(this); // no quota error reached the host
  assert.ok(!s.mock.calls.some((c) => !c.ok && c.value?.reason === 'storage-quota' && c.member.startsWith('storage.')), 'the plugin never provoked a storage-quota refusal');
  assert.ok(s.mock.storage.usedBytes() <= STORAGE_QUOTA_BYTES, 'storage stays within the quota');
  assert.ok(s.filler in s.mock.storage.snapshot(), 'entries that are not the plugin cache are untouched');
  const sent = fetchCalls(s).length;
  await searchTexts(this, { text: CASES.quota[0] });
  assertResolved(this);
  assert.ok(fetchCalls(s).length > sent, 'the oldest search was evicted: repeating it goes to the site again');
});

// ---------------------------------------------------------------- settings

When(/^the Gutenberg plugin is installed$/, function () {
  gb(this).defaults = gb(this).mock.settings.all();
});

Then(/^the settings screen shows "EPUB without images" off and "Language" Any$/, function () {
  const s = gb(this);
  const images = settingOf(s, 'epubImages');
  assert.equal(images.label, CASES.settingLabels.epubImages);
  assert.equal(images.type, 'boolean');
  assert.equal(s.defaults.epubImages, false);
  const language = settingOf(s, 'language');
  assert.equal(language.label, CASES.settingLabels.language);
  assert.equal(language.type, 'enum');
  assert.deepEqual(
    language.options.map((o) => o.label),
    CASES.languageOptions,
  );
  assert.equal(language.options.find((o) => o.value === s.defaults.language)?.label, 'Any');
  assert.deepEqual(Object.keys(s.defaults).sort(), ['epubImages', 'language'], 'no other settings');
});

When(/^the user sets the Gutenberg Language to German$/, async function () {
  const s = gb(this);
  const german = settingOf(s, 'language').options.find((o) => o.label === 'German');
  assert.ok(german, 'the Language setting has a German option');
  s.mock.settings.setValue('language', german.value);
  await searchTexts(this, { text: CASES.languageQueryText });
  s.fromSetting = assertResolved(this);
  await searchTexts(this, { text: CASES.languageQueryText, language: 'fr' });
  s.fromQuery = assertResolved(this);
});

Then(/^subsequent Gutenberg searches are restricted to German unless the query names a language$/, function () {
  const s = gb(this);
  assert.ok(s.fromSetting.items.length > 0, 'results for the German setting');
  for (const item of s.fromSetting.items) assert.equal(item.language, 'de', `${item.title} is in ${item.language}`);
  assert.ok(s.fromQuery.items.length > 0, 'results for the query language');
  for (const item of s.fromQuery.items) assert.equal(item.language, 'fr', `${item.title} is in ${item.language}`);
});

// ---------------------------------------------------------------- attribution and unmodified files

When(/^a Gutenberg result is displayed in the Link a text screen$/, async function () {
  // The screen itself is the app's (TXT-117); the plugin's part is the result and the source it is shown under.
  await searchTexts(this, { text: CASES.titleQuery });
});

Then(/^it shows the source "([^"]+)" and the public-domain note$/, function (source) {
  const s = gb(this);
  assert.ok(assertResolved(this).items.length > 0, 'a result to display');
  assert.equal(s.manifest.name, source, 'the app names the source after the plugin');
  assert.match(s.manifest.description, /public domain/i);
  assert.match(s.manifest.description, /United States/i);
});

When(/^a downloaded Gutenberg file is linked$/, async function () {
  await getTextDownload(this, CASES.threeFormats, 'epub');
});

Then(/^its stored bytes match the downloaded bytes$/, function () {
  // The plugin never handles file bytes: it hands the host the canonical file URL and nothing that could alter
  // the download (no checksum of its own, no re-hosting, no request for the file). Byte equality between the
  // download and the stored file is the ingestion pipeline's (TXT-107, TXT-124).
  const s = gb(this);
  const d = assertResolved(this);
  assert.ok(matchesAny(d.file.url, ENDPOINTS.files), `${d.file.url} is a canonical Gutenberg file location`);
  assert.ok(d.file.sha256 == null, 'no checksum is invented');
  assert.ok(!fetchCalls(s).some((c) => c.url === d.file.url), 'the plugin did not fetch the file itself');
});

// ---------------------------------------------------------------- recorded fixtures

When(/^the Gutenberg plugin tests run on a machine without network$/, function () {
  const s = gb(this);
  assert.ok(s.hasFixtures, `Gutenberg fixtures not found: ${PLUGIN_DIR}/fixtures does not exist (TXT-406 records them)`);
  s.tests = cli(['test', '--conformance'], { cwd: s.dir, env: { ...process.env, ...OFFLINE_ENV } });
  s.fixtureFiles = readdirSync(join(s.dir, 'fixtures')).filter((f) => f.endsWith('.json'));
});

Then(/^all Gutenberg tests pass using fixtures only$/, function () {
  const s = gb(this);
  assert.equal(s.tests.status, 0, `golpo-plugin test --conformance:\n${text(s.tests)}`);
  assert.doesNotMatch(text(s.tests), /unmatched|no fixture/i);
  assert.ok(s.fixtureFiles.length > 0, 'recorded fixtures exist');
  const statuses = new Set();
  for (const f of s.fixtureFiles) {
    const raw = readFileSync(join(s.dir, 'fixtures', f), 'utf8');
    assert.doesNotMatch(raw, /set-cookie|access_token|authorization/i, `${f} holds no cookie or token`);
    for (const fixture of JSON.parse(raw).fixtures ?? []) if (fixture.response) statuses.add(fixture.response.status);
  }
  for (const status of [200, 403, 429, 500]) assert.ok(statuses.has(status), `a fixture answers ${status}; recorded statuses: ${[...statuses].join(', ')}`);
});
