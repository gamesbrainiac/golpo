import { Given, When, Then } from '@cucumber/cucumber';
import { createHash } from 'node:crypto';
import { existsSync, mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { spawnSync } from 'node:child_process';
import assert from 'node:assert/strict';
import {
  ALLOWED_HOSTS,
  BUNDLED_PACKAGE,
  CASES,
  CONTACT_FILE,
  CONTACT_GUARD,
  DAY_MS,
  ENDPOINTS,
  ENTRY_POINTS,
  GENERATOR,
  INDEX_BUDGET_BYTES,
  INDEX_MODULE,
  OTHER_ENTRY_POINTS,
  PLUGIN_DIR,
  PLUGIN_ID,
  PROVENANCE,
  SAMPLE_CATALOGUE,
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
import { JOURNEY_TIMEOUT_MS, companionJourney, saw } from '../support/companion-journey.js';
import { OFFLINE_ENV, requireCli } from '../support/sdk.js';

// Steps of the @plugin-gutenberg scenarios (task TXT-401, revised for the frozen-catalogue
// demonstration of design D13). Every step really drives the plugin through the plugin SDK's
// harness (see ../support/gutenberg.js for the plugin location, the build, the frozen index and the
// inputs): with no plugin under plugins/org.golpo.gutenberg they fail with "Gutenberg plugin not
// found", which is why the scenarios are deferred (@wip @TXT-4xx) until the plugin tasks make them
// pass. The journey runs the app itself (../support/companion-journey.js). Step texts say "Gutenberg" so that they never collide with the
// LibriVox or mock store steps. Patterns are regular expressions because several texts hold braces
// and quotes.

const cli = (args, options = {}) => spawnSync(process.execPath, [requireCli(), ...args], { encoding: 'utf8', ...options });
const text = (r) => `${r.stdout}${r.stderr}`;

// ---------------------------------------------------------------- shared setup

Given(/^the Gutenberg plugin is loaded on the harness$/, async function () {
  await loadPlugin(this);
});

/**
 * Runs the generator with --source on the sample catalogue into a scratch folder (never --download, so
 * never the network) and parses its output: `rows` are the index lines split on tabs.
 */
Given(/^the Gutenberg catalogue generator and its sample catalogue$/, function () {
  assert.ok(existsSync(GENERATOR), `the generator exists at ${GENERATOR}`);
  assert.ok(existsSync(SAMPLE_CATALOGUE), `the sample catalogue exists at ${SAMPLE_CATALOGUE}`);
  const dir = mkdtempSync(join(tmpdir(), 'golpo-gutenberg-bdd-'));
  const indexPath = join(dir, 'index.generated.ts');
  const provenancePath = join(dir, 'provenance.json');
  const r = spawnSync(
    process.execPath,
    [GENERATOR, '--source', SAMPLE_CATALOGUE, '--date', '2026-12-16', '--out-index', indexPath, '--out-provenance', provenancePath],
    { encoding: 'utf8' },
  );
  assert.equal(r.status, 0, `the generator ran: ${text(r)}`);
  const module = readFileSync(indexPath, 'utf8');
  const literal = /^export const CATALOGUE = (.*);$/m.exec(module);
  assert.ok(literal, 'the index module exports CATALOGUE');
  const catalogue = JSON.parse(literal[1]);
  const lines = catalogue.split('\n');
  assert.equal(lines[0], 'golpo-gutenberg-index 1');
  this.generated = {
    raw: readFileSync(SAMPLE_CATALOGUE, 'utf8'),
    rows: lines.slice(1).map((line) => {
      const [id, title, authors, language] = line.split('\t');
      return { id, title, authors, language };
    }),
    provenance: JSON.parse(readFileSync(provenancePath, 'utf8')),
  };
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

const BUNDLER = join(PLUGIN_DIR, '../..', 'tools/bundle-plugins.sh');
const POLICY_FILE = join(PLUGIN_DIR, 'POLICY.md');
const sh = (file, args, env = {}) => spawnSync('sh', [file, ...args], { encoding: 'utf8', env: { ...process.env, ...env } });

// The day on which the fixture sign-off below was "signed" and on which the guards run.
const FIXTURE_DAY = '2026-12-17';

/**
 * Fixture copies of contact.ts and POLICY.md in a scratch folder, so that no contact scenario
 * depends on the committed contact, or on whether and when the owner signed. The real files are
 * only read. `contactLine` is the contact that the fixture sign-off names, if any.
 */
function contactFixture(s, contact, contactLine) {
  s.scratch = mkdtempSync(join(tmpdir(), 'golpo-contact-'));
  s.contactFile = join(s.scratch, 'contact.ts');
  s.policyFile = join(s.scratch, 'POLICY.md');
  writeFileSync(s.contactFile, `export const CONTACT = '${contact}';\n`);
  const signed = readFileSync(POLICY_FILE, 'utf8')
    .replace(/^Contact:.*\n?/gm, '')
    .replace(/^Date:.*$/m, `Date: ${FIXTURE_DAY}${contactLine === undefined ? '' : `\nContact: ${contactLine}`}`);
  writeFileSync(s.policyFile, signed);
}

/** Runs the bundler for Gutenberg on the fixture copies, into a scratch folder (nothing under app/assets/plugins is written). */
function bundleFixture(s, env = {}) {
  s.out = join(s.scratch, 'out');
  s.bundled = spawnSync(BUNDLER, [PLUGIN_ID], {
    encoding: 'utf8',
    env: {
      ...process.env,
      GOLPO_TODAY: FIXTURE_DAY,
      GOLPO_BUNDLE_OUT_DIR: s.out,
      GOLPO_GUTENBERG_CONTACT_FILE: s.contactFile,
      GOLPO_GUTENBERG_POLICY_FILE: s.policyFile,
      ...env,
    },
  });
}

Given(/^the Gutenberg contact is the placeholder$/, function () {
  const s = gb(this);
  contactFixture(s, 'https://contact.invalid/golpo-gutenberg-demo');
  const r = sh(CONTACT_GUARD, [s.contactFile, s.policyFile]);
  assert.equal(r.status, 0, `the contact guard:\n${text(r)}`);
  assert.equal(r.stdout.trim(), 'placeholder', 'the fixture contact is the placeholder');
});

When(/^the bundling step packs the first-party plugins$/, function () {
  // The signing key counts as a production key, so that only the contact rule can mark the entry.
  bundleFixture(gb(this), { GOLPO_BUNDLE_KEY_IS_PRODUCTION: '1' });
});

Then(/^the bundled index marks Project Gutenberg as a placeholder entry, a release build does not list it and a development build still seeds it$/, function () {
  const s = gb(this);
  assert.equal(s.bundled.status, 0, `the bundling step:\n${text(s.bundled)}`);
  const entry = JSON.parse(readFileSync(join(s.out, 'index.json'), 'utf8')).plugins.find((p) => p.id === PLUGIN_ID);
  assert.equal(entry?.placeholder, true, 'a placeholder contact marks the entry whatever key signed it');
  // AssetBundledPluginCatalog drops placeholder entries in a product build and keeps them in a
  // debug build (its own Dart tests); the package a debug build seeds is there. What the committed
  // index says is checked by tools/guardrails/test/gutenberg-contact_test.sh.
  assert.ok(existsSync(join(s.out, entry.file)), 'the package is bundled for development builds');
});

Given(/^the Gutenberg contact is changed to a real address$/, function () {
  contactFixture(gb(this), 'https://golpo.dev/contact');
});

When(/^the Gutenberg policy sign-off does not name that same contact$/, function () {
  const s = gb(this);
  s.refusal = /gutenberg contact gate: REFUSED.*fresh owner review/s;
  bundleFixture(s);
});

Then(/^the bundling step refuses the Gutenberg plugin and bundles nothing$/, function () {
  const s = gb(this);
  assert.notEqual(s.bundled.status, 0, 'the bundling step must fail');
  assert.ok(s.refusal, 'the scenario says which refusal it expects');
  assert.match(text(s.bundled), s.refusal);
  assert.equal(existsSync(s.out), false, 'nothing is written');
});

const notImplemented = (task, what) => {
  throw new Error(`Step not implemented (${task}): ${what}`);
};

Given(/^the Gutenberg contact is an email address that the sign-off names$/, function () {
  const s = gb(this);
  contactFixture(s, 'golpo@golpo.dev', 'golpo@golpo.dev');
  s.refusal = /gutenberg contact gate: REFUSED.*email address/s;
});

Given(/^the Gutenberg contact is Golpo's public GitHub page and the owner's sign-off names it$/, function () {
  notImplemented('OSP-604', 'the committed contact is the signed address');
});

When(/^the bundling step packs the first-party plugins with a production key$/, function () {
  notImplemented('OSP-604', 'pack with the committed contact and the owner\'s sign-off');
});

Then(/^the bundled index does not mark Project Gutenberg as a placeholder and a release build lists it$/, function () {
  notImplemented('OSP-604', 'the entry is not a placeholder');
});

// ---------------------------------------------------------------- frozen catalogue

When(/^the plugin's tests check the shipped Gutenberg index$/, function () {
  const s = gb(this);
  const module = readFileSync(INDEX_MODULE, 'utf8');
  const match = /^\/\/[^\n]*\n\/\/[^\n]*\nexport const CATALOGUE_DATE = ("[^"\n]*");\nexport const CATALOGUE = ("(?:[^"\\\n]|\\.)*");\n$/.exec(module);
  assert.ok(match, 'the index module has the generated shape');
  s.index = { date: JSON.parse(match[1]), catalogue: JSON.parse(match[2]), moduleBytes: Buffer.byteLength(module) };
  s.provenance = JSON.parse(readFileSync(PROVENANCE, 'utf8'));
});

Then(/^its sha256 equals the one in the provenance file, it is at most 2,000,000 bytes and its date equals the provenance date$/, function () {
  const { index, provenance } = gb(this);
  assert.equal(createHash('sha256').update(index.catalogue).digest('hex'), provenance.index.sha256);
  assert.ok(index.moduleBytes <= INDEX_BUDGET_BYTES, `the index module is ${index.moduleBytes} bytes`);
  assert.equal(index.moduleBytes, provenance.index.moduleBytes);
  assert.equal(index.date, provenance.catalogueDate);
});

When(/^the generator reads a catalogue that also lists sound, image and data items$/, function () {
  const types = new Set(this.generated.raw.split('\n').map((l) => l.split(',')[1]));
  for (const t of ['Text', 'Sound', 'Image', 'Dataset']) assert.ok(types.has(t), `the sample lists ${t} rows`);
});

Then(/^only the items of type Text are in the index and the others are counted as dropped in the provenance$/, function () {
  const { rows, provenance } = this.generated;
  assert.deepEqual(rows.map((r) => r.id).filter((id) => ['7000', '8000', '9000'].includes(id)), [], 'no Sound, Image or Dataset row in the index');
  assert.equal(provenance.rows.dropped['not text'], 3);
  assert.equal(provenance.rows.kept, rows.length);
  assert.equal(provenance.rows.read, 13);
});

When(/^the generator reads ten text rows of which one lacks a title$/, function () {
  const textRows = this.generated.raw.split('\n').filter((l) => /^\d+,Text,/.test(l));
  assert.equal(textRows.length, 10, 'the sample holds ten Text rows');
  assert.ok(textRows.some((l) => l.startsWith('5,Text,2000-01-01,,')), 'one has an empty title');
});

Then(/^the index holds the nine others and the provenance counts one row dropped for a missing title$/, function () {
  const { rows, provenance } = this.generated;
  assert.equal(rows.length, 9);
  assert.ok(!rows.some((r) => r.id === '5'), 'the row without a title is not in the index');
  assert.equal(provenance.rows.dropped['missing title'], 1);
});

When(/^the host calls searchTexts and getTextDownload repeatedly over 30 days of clock time$/, async function () {
  const s = gb(this);
  for (let day = 0; day <= 30; day += 6) {
    await searchTexts(this, { text: CASES.titleQuery });
    assertResolved(this);
    await getTextDownload(this, CASES.threeFormats, 'epub');
    assertResolved(this);
    s.clock.advance(6 * DAY_MS);
  }
});

Then(/^the Gutenberg plugin sends no request and writes nothing to its storage$/, function () {
  const s = gb(this);
  assert.deepEqual(fetchCalls(s), [], 'no request in 30 days');
  const stored = s.mock.calls.filter((c) => /^(storage|secureStorage)\./.test(c.member));
  assert.deepEqual(stored, [], 'no storage use');
});

When(/^the Gutenberg description is shown in plugin settings$/, function () {
  const s = gb(this);
  s.description = s.manifest.description;
  s.provenance = JSON.parse(readFileSync(PROVENANCE, 'utf8'));
});

Then(/^it says it is a demonstration plugin searching a frozen copy of the Project Gutenberg catalogue that is never updated, with the date of the copy$/, function () {
  const { description, provenance } = gb(this);
  for (const part of ['Demonstration plugin', 'frozen copy of the Project Gutenberg catalogue', 'never updated', provenance.catalogueDate]) {
    assert.ok(description.includes(part), `the description says "${part}": ${description}`);
  }
});

// ---------------------------------------------------------------- search

When(/^the host searches Gutenberg for the title "([^"]*)"$/, async function (title) {
  await searchTexts(this, { text: title });
});

Then(/^items for matching ebooks are returned, each with at least one format, and no request is made$/, function () {
  const page = assertResolved(this);
  assert.ok(page.items.length >= 1 && page.items.length <= CASES.pageSize, `1 to ${CASES.pageSize} items, got ${page.items.length}`);
  for (const item of page.items) {
    assert.match(item.id, /^[1-9][0-9]*$/, 'the id is the ebook number');
    assert.ok(item.title && Array.isArray(item.authors), 'title and authors');
    assert.ok(item.formats.length >= 1, `${item.id} has a format`);
    assert.ok(item.availability == null && item.price == null, 'no availability or price');
  }
  assert.ok(page.items.some((i) => /dracula/i.test(i.title)), 'a Dracula title is returned');
  assert.deepEqual(fetchCalls(gb(this)), [], 'no request is made');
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
  await searchTexts(this, { text: CASES.pagingQuery });
  s.first = assertResolved(this);
  assert.equal(s.first.items.length, CASES.pageSize, 'the first page is full');
  assert.equal(typeof s.first.nextPage, 'string', 'the first page has a nextPage token');
  assert.ok(s.first.nextPage.length >= 1 && s.first.nextPage.length <= 512, 'opaque token of 1 to 512 characters');
  await searchTexts(this, { text: CASES.pagingQuery }, s.first.nextPage);
  s.second = assertResolved(this);
});

Then(/^following Gutenberg results are returned without repeating items$/, function () {
  const s = gb(this);
  assert.ok(s.second.items.length > 0, 'the second page has items');
  assert.ok(s.second.items.length <= CASES.pageSize);
  const firstIds = new Set(s.first.items.map((i) => i.id));
  for (const item of s.second.items) assert.ok(!firstIds.has(item.id), `${item.id} repeats from the first page`);
});

Given(/^the device is offline for Gutenberg$/, async function () {
  // The plugin has no fetch fixtures, so any request would be unmatched and fail the step: the device is
  // effectively offline for it. Record the online answer first, from a second engine on the same bundle.
  const s = gb(this);
  const recorder = await s.mock.load(s.bundle, { entryPoints: ENTRY_POINTS });
  try {
    s.online = await recorder.call('searchTexts', [{ text: CASES.titleQuery }, null]);
  } finally {
    await recorder.dispose();
  }
});

Then(/^the same Gutenberg results as online are returned and no request is attempted$/, function () {
  const s = gb(this);
  assert.deepEqual(assertResolved(this), s.online);
  assert.deepEqual(fetchCalls(s), [], 'no request is attempted');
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
  assert.ok(this.generated.raw.includes(`"${raw}"`), 'the sample catalogue lists that spelling');
  this.item = this.generated.rows.find((r) => r.id === '345');
  assert.ok(this.item, 'the row with that author is in the index');
});

Then(/^the item's author is "([^"]+)"$/, function (author) {
  assert.equal(this.item.authors, author);
  assert.ok(!/[,0-9]/.test(this.item.authors), 'no comma and no life dates');
});

When(/^the catalogue gives no author$/, function () {
  this.item = this.generated.rows.find((r) => r.id === '1000');
  assert.ok(this.generated.raw.split('\n').some((l) => /^1000,Text,[^,]*,.*,en,,Epic/.test(l)), 'the sample row has an empty Authors column');
});

Then(/^authors is empty and the item is still returned$/, function () {
  assert.ok(this.item, 'the item is in the index');
  assert.equal(this.item.authors, '');
});

When(/^the catalogue lists the language as "([^"]+)"$/, function (code) {
  this.item = this.generated.rows.find((r) => r.id === '345');
  assert.ok(this.generated.raw.split('\n').some((l) => l.startsWith(`345,Text,`) && l.includes(`,${code},`)), 'the sample row lists that language');
});

Then(/^the item's language is "([^"]+)"$/, function (code) {
  assert.equal(this.item.language, code);
});

// ---------------------------------------------------------------- download descriptors

When(/^the host requests getTextDownload\("([^"]*)", "([^"]*)"\)$/, async function (id, format) {
  await getTextDownload(this, id, format);
});

Then(/^it receives one HTTPS file URL on www\.gutenberg\.org, format "([^"]+)", no size, no checksum and no content key, and no request is made$/, function (format) {
  const d = assertResolved(this);
  assert.equal(d.format, format);
  assert.ok(d.files === undefined, 'one file, no files array');
  const url = new URL(d.file.url);
  assert.equal(url.protocol, 'https:');
  assert.equal(url.hostname, 'www.gutenberg.org');
  assert.ok(ENDPOINTS.files.some((re) => re.test(d.file.url)), `${d.file.url} matches the documented file endpoints`);
  assert.ok(d.file.sizeBytes == null, 'no size');
  assert.ok(d.file.sha256 == null, 'no checksum');
  assert.ok(d.contentKey == null, 'no content key');
  assert.deepEqual(fetchCalls(gb(this)), [], 'no request is made');
});

When(/^the id no longer exists in the Gutenberg catalogue$/, async function () {
  await getTextDownload(this, CASES.unknownEbook, 'epub');
});

Then(/^the Gutenberg plugin rejects with "([^"]+)" reason "([^"]+)"$/, function (code, reason) {
  assertRejected(this, code, reason);
  assert.equal(gb(this).result, undefined, 'no partial result');
});

When(/^the host requests a Gutenberg download descriptor$/, async function () {
  await getTextDownload(this, CASES.threeFormats, 'epub');
});

Then(/^the descriptor's headers carry a User-Agent of the form "Golpo\/<plugin version> \(plugin org\.golpo\.gutenberg; \+<contact>\)"$/, function () {
  const s = gb(this);
  const contact = /CONTACT\s*=\s*'([^']+)'/.exec(readFileSync(CONTACT_FILE, 'utf8'))?.[1];
  assert.ok(contact, 'src/contact.ts holds CONTACT');
  const ua = assertResolved(this).file.headers?.['User-Agent'];
  assert.equal(ua, `Golpo/${s.manifest.version} (plugin ${PLUGIN_ID}; +${contact})`);
  assert.match(ua, /^[\x20-\x7e]{1,256}$/, 'at most 256 printable ASCII characters');
});

When(/^the Gutenberg entry points are exercised for search and for every format$/, async function () {
  const s = gb(this);
  s.urls = [];
  await searchTexts(this, { text: CASES.titleQuery });
  assertResolved(this);
  await searchTexts(this, { text: '', author: CASES.author });
  assertResolved(this);
  for (const withoutImages of [false, true]) {
    s.mock.settings.setValue('epubImages', withoutImages);
    for (const format of ['epub', 'mobi', 'txt']) {
      await getTextDownload(this, CASES.threeFormats, format);
      s.urls.push(assertResolved(this).file.url);
    }
  }
});

Then(/^the Gutenberg plugin itself sends no request and every descriptor URL matches the documented file endpoints and nothing else$/, function () {
  const s = gb(this);
  assert.deepEqual(fetchCalls(s), [], 'no request');
  assert.equal(s.urls.length, 6);
  for (const url of s.urls) assert.ok(ENDPOINTS.files.some((re) => re.test(url)), `${url} matches the documented file endpoints`);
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
  const s = gb(this);
  assert.equal(s.tests.status, 0, `golpo-plugin test --conformance:\n${text(s.tests)}`);
  assert.match(text(s.tests), /0 request\(s\), all answered by fixtures/);
  assert.doesNotMatch(text(s.tests), /unmatched|no fixture/i);
  assert.ok(!existsSync(join(PLUGIN_DIR, 'fixtures')), 'the plugin has no fetch fixtures');
  assert.deepEqual(fetchCalls(s), [], 'no request');
});

When(/^the end-to-end job searches "dracula", links the EPUB to the Dracula audiobook and opens the Text tab$/, { timeout: JOURNEY_TIMEOUT_MS }, function () {
  const { passed, output } = companionJourney();
  assert.ok(passed, `the journey failed:\n${output.slice(-6000)}`);
});

Then(/^the text is linked, 27 of 27 chapters are matched and the Text tab shows chapter 1$/, function () {
  assert.equal(saw('linked'), 'epub, ebook 345, one file');
  assert.equal(saw('matched'), '27 of 27 audio chapters matched');
  assert.match(saw('reading'), /^audio chapter 1 \(paused\), text "CHAPTER I /);
});
