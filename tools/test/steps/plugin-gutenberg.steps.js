import { Given, When, Then } from '@cucumber/cucumber';
import { existsSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import assert from 'node:assert/strict';
import {
  ALLOWED_HOSTS,
  BUNDLED_PACKAGE,
  CASES,
  OTHER_ENTRY_POINTS,
  PLUGIN_DIR,
  PLUGIN_ID,
  assertRejected,
  assertResolved,
  callEntry,
  fetchCalls,
  getTextDownload,
  gb,
  itemOf,
  loadPlugin,
  searchTexts,
  settingOf,
} from '../support/gutenberg.js';
import { OFFLINE_ENV, requireCli } from '../support/sdk.js';

// Steps of the @plugin-gutenberg scenarios (task TXT-401, revised for the frozen-catalogue
// demonstration of design D13). Every step really drives the plugin through the plugin SDK's
// harness (see ../support/gutenberg.js for the plugin location, the build, the frozen index and the
// inputs): with no plugin under plugins/org.golpo.gutenberg they fail with "Gutenberg plugin not
// found", which is why the scenarios are deferred (@wip @TXT-4xx) until the plugin tasks make them
// pass. Steps added by the revision are stubs that fail with "pending (<task>)" and say what the
// implementing task must assert. Step texts say "Gutenberg" so that they never collide with the
// LibriVox or mock store steps. Patterns are regular expressions because several texts hold braces
// and quotes.

const cli = (args, options = {}) => spawnSync(process.execPath, [requireCli(), ...args], { encoding: 'utf8', ...options });
const text = (r) => `${r.stdout}${r.stderr}`;
const pending = (task, what) => {
  throw new Error(`pending (${task}): ${what}`);
};

// ---------------------------------------------------------------- shared setup

Given(/^the Gutenberg plugin is loaded on the harness$/, async function () {
  await loadPlugin(this);
});

Given(/^the Gutenberg catalogue generator and its sample catalogue$/, function () {
  pending('TXT-406', 'check that scripts/build-catalogue.mjs and test/fixtures/catalogue-sample.csv exist (support: GENERATOR, SAMPLE_CATALOGUE) and run the generator with --source on the sample into a scratch folder, never with --download');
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

// ---------------------------------------------------------------- bundled in development builds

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

Given(/^the Gutenberg contact is the placeholder$/, function () {
  pending('TXT-410', 'run tools/guardrails/gutenberg-contact.sh (support: CONTACT_GUARD) on the committed src/contact.ts and assert it reports the placeholder (an address under .invalid)');
});

When(/^the bundling step packs the first-party plugins$/, function () {
  pending('TXT-410', 'run tools/bundle-plugins.sh --check (or into a scratch copy of the repository) so the Gutenberg entry of app/assets/plugins/index.json is produced');
});

Then(/^the bundled index marks Project Gutenberg as a placeholder entry, a release build does not list it and a development build still seeds it$/, function () {
  pending('TXT-410', 'assert the org.golpo.gutenberg entry of the bundled index (support: BUNDLED_INDEX) has "placeholder": true, which AssetBundledPluginCatalog drops in a product build and keeps in a debug build');
});

Given(/^the Gutenberg contact is changed to a real address$/, function () {
  pending('TXT-410', 'in a scratch copy of the repository, set CONTACT in plugins/org.golpo.gutenberg/src/contact.ts to a real-looking https address that is not under .invalid or example.*');
});

When(/^the Gutenberg policy sign-off does not name that same contact$/, function () {
  pending('TXT-410', 'leave the scratch POLICY.md "## Owner sign-off" section without a Contact: line equal to the new address, then run the scratch tools/bundle-plugins.sh org.golpo.gutenberg');
});

Then(/^the bundling step refuses the Gutenberg plugin and bundles nothing$/, function () {
  pending('TXT-410', 'assert the bundling step exits non-zero naming the missing fresh review and writes nothing to the scratch app/assets/plugins/');
});

// ---------------------------------------------------------------- frozen catalogue

When(/^the plugin's tests check the shipped Gutenberg index$/, function () {
  pending('TXT-407', 'read src/catalogue/index.generated.ts and catalogue/provenance.json (support: INDEX_MODULE, PROVENANCE)');
});

Then(/^its sha256 equals the one in the provenance file, it is at most 2,000,000 bytes and its date equals the provenance date$/, function () {
  pending('TXT-407', 'assert sha256 of the CATALOGUE string (UTF-8) equals provenance.index.sha256, its byte length is at most INDEX_BUDGET_BYTES and CATALOGUE_DATE equals the provenance download date');
});

When(/^the generator reads a catalogue that also lists sound, image and data items$/, function () {
  pending('TXT-406', 'run the generator on the sample catalogue, which holds Sound, Image and Dataset rows besides Text rows');
});

Then(/^only the items of type Text are in the index and the others are counted as dropped in the provenance$/, function () {
  pending('TXT-406', 'assert the scratch index holds only the sample Text rows and the scratch provenance counts the other rows under a "not text" drop reason');
});

When(/^the generator reads ten text rows of which one lacks a title$/, function () {
  pending('TXT-406', 'run the generator on the sample catalogue, whose ten Text rows in a supported language include one with an empty Title');
});

Then(/^the index holds the nine others and the provenance counts one row dropped for a missing title$/, function () {
  pending('TXT-406', 'assert the scratch index has those nine rows and the scratch provenance counts exactly one row dropped for a missing title');
});

When(/^the host calls searchTexts and getTextDownload repeatedly over 30 days of clock time$/, function () {
  pending('TXT-409', 'call searchTexts and getTextDownload several times, advancing the harness clock by DAY_MS between calls up to 30 days');
});

Then(/^the Gutenberg plugin sends no request and writes nothing to its storage$/, function () {
  pending('TXT-409', 'assert fetchCalls is empty and the mock host storage is empty (no storage.set call)');
});

When(/^the Gutenberg description is shown in plugin settings$/, function () {
  pending('TXT-407', 'read the manifest description and CATALOGUE_DATE of the built plugin');
});

Then(/^it says it is a demonstration plugin searching a frozen copy of the Project Gutenberg catalogue that is never updated, with the date of the copy$/, function () {
  pending('TXT-407', 'assert the description contains "Demonstration plugin", "frozen copy of the Project Gutenberg catalogue", "never updated" and the provenance download date');
});

// ---------------------------------------------------------------- search

When(/^the host searches Gutenberg for the title "([^"]*)"$/, async function (title) {
  await searchTexts(this, { text: title });
});

Then(/^items for matching ebooks are returned, each with at least one format, and no request is made$/, function () {
  pending('TXT-408', 'assert 1 to 25 items with numeric ebook-number ids, title, authors, at least one format, no availability or price, one Dracula title, and fetchCalls empty');
});

When(/^the host searches Gutenberg with empty text and author "([^"]*)"$/, async function (author) {
  await searchTexts(this, { text: '', author });
});

Then(/^only ebooks credited to that author are returned$/, function () {
  const page = assertResolved(this);
  assert.ok(page.items.length > 0, 'at least one item');
  for (const item of page.items) {
    assert.ok(item.authors.some((a) => a.includes('Stoker')), `${item.title} is credited to ${item.authors.join(', ')}`);
  }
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
});

Given(/^the device is offline for Gutenberg$/, function () {
  pending('TXT-408', 'record an online search for CASES.titleQuery first, then make every host.fetch fail as offline (the mock host has no fetch fixtures, so any request is unmatched)');
});

Then(/^the same Gutenberg results as online are returned and no request is attempted$/, function () {
  pending('TXT-408', 'assert the offline result deep-equals the online one and fetchCalls is empty');
});

When(/^no ebook in the frozen Gutenberg index matches the query$/, async function () {
  await searchTexts(this, { text: CASES.noMatches });
});

Then(/^searchTexts resolves with empty items and no nextPage$/, function () {
  const page = assertResolved(this);
  assert.deepEqual(page.items, []);
  assert.ok(page.nextPage === undefined || page.nextPage === null, 'no nextPage');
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
  for (const f of item.formats) assert.ok(f.sizeBytes === undefined || f.sizeBytes === null, `no size for ${f.format}: the catalogue file states none`);
});

When(/^the same ebook is searched on Gutenberg$/, async function () {
  await searchTexts(this, { text: CASES.titleQuery });
});

Then(/^epub is labelled "([^"]+)" and its descriptor points to that variant$/, async function (label) {
  const item = itemOf(assertResolved(this), CASES.threeFormats);
  assert.equal(item.formats.find((f) => f.format === 'epub')?.label, label);
  await getTextDownload(this, CASES.threeFormats, 'epub');
  const descriptor = assertResolved(this);
  assert.match(descriptor.file.url, CASES.noImagesUrl, 'the descriptor points to the variant without images');
});

// ---------------------------------------------------------------- authors and language (generator)

When(/^the catalogue lists "([^"]+)"$/, function (raw) {
  assert.equal(raw, CASES.rawAuthor, 'the sample catalogue holds this author spelling');
  pending('TXT-406', 'find the sample row whose Authors column is this spelling in the generator output');
});

Then(/^the item's author is "([^"]+)"$/, function () {
  pending('TXT-406', 'assert that row of the scratch index lists this author, with no comma and no life dates');
});

When(/^the catalogue gives no author$/, function () {
  pending('TXT-406', 'find the sample Text row with an empty Authors column in the generator output');
});

Then(/^authors is empty and the item is still returned$/, function () {
  pending('TXT-406', 'assert that row is in the scratch index with an empty authors field');
});

When(/^the catalogue lists the language as "([^"]+)"$/, function () {
  pending('TXT-406', 'find a sample row whose Language column starts with this code in the generator output');
});

Then(/^the item's language is "([^"]+)"$/, function () {
  pending('TXT-406', 'assert that row of the scratch index has exactly this language code');
});

// ---------------------------------------------------------------- download descriptors

When(/^the host requests getTextDownload\("([^"]*)", "([^"]*)"\)$/, async function (id, format) {
  await getTextDownload(this, id, format);
});

Then(/^it receives one HTTPS file URL on www\.gutenberg\.org, format "([^"]+)", no size, no checksum and no content key, and no request is made$/, function () {
  pending('TXT-409', 'assert format, an https URL on www.gutenberg.org matching ENDPOINTS.files, no file.sizeBytes, no file.sha256, no contentKey, no files array, and fetchCalls empty');
});

When(/^the id no longer exists in the Gutenberg catalogue$/, async function () {
  await getTextDownload(this, CASES.unknownEbook, 'epub');
});

Then(/^the Gutenberg plugin rejects with "([^"]+)" reason "([^"]+)"$/, function (code, reason) {
  assertRejected(this, code, reason);
  assert.equal(gb(this).result, undefined, 'no partial result');
});

When(/^the host requests a Gutenberg download descriptor$/, function () {
  pending('TXT-409', 'call getTextDownload(CASES.threeFormats, "epub")');
});

Then(/^the descriptor's headers carry a User-Agent of the form "Golpo\/<plugin version> \(plugin org\.golpo\.gutenberg; \+<contact>\)"$/, function () {
  pending('TXT-409', 'assert file.headers["User-Agent"] matches Golpo/<manifest version> (plugin org.golpo.gutenberg; +<CONTACT of src/contact.ts>) and is at most 256 printable ASCII characters');
});

When(/^the Gutenberg entry points are exercised for search and for every format$/, function () {
  pending('TXT-409', 'search by title and by author, then call getTextDownload for epub (both image settings), mobi and txt, keeping every descriptor URL');
});

Then(/^the Gutenberg plugin itself sends no request and every descriptor URL matches the documented file endpoints and nothing else$/, function () {
  pending('TXT-409', 'assert fetchCalls is empty and every kept URL matches ENDPOINTS.files');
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
  assert.ok(d.file.sha256 == null, 'no checksum is invented');
  assert.equal(fetchCalls(s).length, 0, 'the plugin did not fetch the file itself');
});

// ---------------------------------------------------------------- offline tests and journey

When(/^the Gutenberg plugin tests run on a machine without network$/, function () {
  const s = gb(this);
  s.tests = cli(['test', '--conformance'], { cwd: s.dir, env: { ...process.env, ...OFFLINE_ENV } });
});

Then(/^all Gutenberg tests pass and none of them attempts a request$/, function () {
  pending('TXT-413', 'assert the offline test run exits 0, reports no unmatched request, and that the plugin has no fetch fixtures and its tests never pass --download to the generator');
});

When(/^the end-to-end job searches "dracula", links the EPUB to the Dracula audiobook and opens the Text tab$/, function () {
  pending('TXT-502', 'run the companion-text journey integration test (app/integration_test/companion_text_journey_test.dart) against a recorded copy of the Dracula EPUB');
});

Then(/^the text is linked, 27 of 27 chapters are matched and the Text tab shows chapter 1$/, function () {
  pending('TXT-502', 'assert the journey test reports the link, "27 of 27 audio chapters matched" and chapter 1 in the Text tab');
});
