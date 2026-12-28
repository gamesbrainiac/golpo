import { createHash } from 'node:crypto';
import { copyFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { spawnSync } from 'node:child_process';
import assert from 'node:assert/strict';
import { After, Given, Then, When } from '@cucumber/cucumber';
import { repoRoot } from '../support/author-docs.js';
import { addVersion, AltstoreError, assetUrl, withdrawVersion } from '../../release/altstore.mjs';
import { audit, checkListed } from '../../release/entitlements.mjs';
import { checkIpa, readVersionsEnv } from '../../release/ipa-check.mjs';
import { packApp, readZip } from '../../release/ipa-zip.mjs';
import { ipaName } from '../../release/assets.mjs';
import { validateSource } from '../../release/schema/validate.mjs';
import { createIpaCommandFixture, runIpaCommand, writeApp } from '../../release/test/make-ipa-fixture.mjs';

// Steps of the @open-distribution-ios @tooling scenarios. OPN-301 wrote every step as a stub; the implementing tasks
// and OPN-312 made the steps of the scenarios that are true real (below). A stub that is left fails with "pending
// (<task>)": the scenario it belongs to is @owner-run (a device or the simulator) or @wip with the task that will make
// it true. Cucumber matches a step by its text whatever its keyword, so each text is registered once.
// What a real step checks is the code and the files of the repository: tools/release (altstore.mjs, ipa-check.mjs,
// make-ipa.sh, entitlements.mjs, source-check.mjs, the pinned validator), the real iOS entitlement and property list
// files, docs/installing-open.md and the AltStore base. The IPAs and releases are stand-ins made in a temp folder.

const stub = (text, pattern, task) => Given(new RegExp(pattern), () => {
  throw new Error(`pending (${task}): ${text}`);
});

// Not true yet: the source is published by `make release-publish` and the releases repository exists (tasks 4.9, 5.2).
stub("the source address is requested after a release", "^the source address is requested after a release$", 'OPN-502');
stub("it returns valid JSON over HTTPS without authentication", "^it returns valid JSON over HTTPS without authentication$", 'OPN-502');
// Owner-run: a real iPhone with AltStore, or the macOS simulator (docs/downloads-device-checklist.md, check 29).
const OWNER = 'owner-run';
stub("the iOS build check builds a simulator app with the extension target removed", "^the iOS build check builds a simulator app with the extension target removed$", OWNER);
stub("the app launches and the extension-absent journey passes", "^the app launches and the extension-absent journey passes$", OWNER);
stub("the extension is installed", "^the extension is installed$", OWNER);
stub("download progress appears as a Live Activity", "^download progress appears as a Live Activity$", OWNER);
stub("the app is sent to the background during playback", "^the app is sent to the background during playback$", OWNER);
stub("audio continues and lock-screen controls respond", "^audio continues and lock-screen controls respond$", OWNER);
stub("a download is running and the app is backgrounded", "^a download is running and the app is backgrounded$", OWNER);
stub("it continues or resumes without losing progress", "^it continues or resumes without losing progress$", OWNER);
stub("a reader follows the guide on a fresh device with AltStore", "^a reader follows the guide on a fresh device with AltStore$", OWNER);
stub("the steps lead to the app installed from the source", "^the steps lead to the app installed from the source$", OWNER);

// OPN-303: the pinned schema, its validator and the pin detector (tools/release/schema/).
const SCHEMA_DIR = join(repoRoot, 'tools/release/schema');
const BASE = 'https://github.com/gamesbrainiac/golpo-releases/releases/download';
const exampleSource = () => ({
  name: 'Example Source',
  identifier: 'example.source',
  apps: [{
    name: 'Example',
    bundleIdentifier: 'me.nafiulis.golpo.open',
    developerName: 'Example Developer',
    localizedDescription: 'Example description',
    iconURL: 'https://example.com/icon.png',
    tintColor: '#112233',
    screenshotURLs: ['https://example.com/one.png'],
    versions: [{
      version: '1.4.0',
      buildVersion: '1040099',
      date: '2026-01-01T00:00:00Z',
      size: 1234567,
      downloadURL: `${BASE}/v1.4.0/golpo-open-1.4.0.ipa`,
      minOSVersion: '16.1',
      localizedDescription: 'Example notes',
    }],
    appPermissions: { entitlements: ['Example entitlement'], privacy: { NSExampleUsageDescription: 'Example reason' } },
  }],
});
function validate(world, source) {
  world.scratch = mkdtempSync(join(tmpdir(), 'golpo-source-'));
  const file = join(world.scratch, 'source.json');
  writeFileSync(file, JSON.stringify(source));
  world.result = null;
  world.createFixtureRepo();
  world.run(process.execPath, [join(SCHEMA_DIR, 'validate.mjs'), file]);
}

When('the generated source is validated', function () {
  validate(this, exampleSource());
});
Then('validation passes', function () {
  this.assertExitCode(0);
  this.assertOutputContains('source valid');
});
When('a field has the wrong type', function () {
  const source = exampleSource();
  source.apps[0].versions[0].size = '1234567';
  validate(this, source);
});
Then('validation fails and the release is not published', function () {
  // The release job runs this validator and stops on a non-zero exit, before anything is published.
  this.assertFailed();
  this.assertOutputContains('$.apps[0].versions[0].size: must be of type integer, got string');
});
When('the pinned schema file changes', function () {
  this.createFixtureRepo();
  const dir = join(this.repoDir, 'schema');
  mkdirSync(dir);
  copyFileSync(join(SCHEMA_DIR, 'altstore-source.schema.json'), join(dir, 'schema.json'));
  copyFileSync(join(SCHEMA_DIR, 'altstore-source.schema.pin.json'), join(dir, 'pin.json'));
  writeFileSync(join(dir, 'schema.json'), readFileSync(join(dir, 'schema.json'), 'utf8').replace('"16.1"', '"16.2"'));
  this.run(process.execPath, [join(SCHEMA_DIR, 'pin.mjs'), '--schema', join(dir, 'schema.json'), '--pin', join(dir, 'pin.json')]);
});
Then('the change is flagged for owner review', function () {
  this.assertFailed();
  this.assertOutputContains('without an owner-approved marker');
  assert.match(this.result.stderr, /owner reviews the change/);
});

// OPN-305: `make release-check-source` (tools/release/source-check.mjs) on a fixture release.
const CHECK = join(repoRoot, 'tools/release/source-check.mjs');
const IPA_BYTES = Buffer.from('fixture ipa bytes, 27 bytes');
const releaseSource = () => {
  const source = exampleSource();
  source.apps[0].versions[0].size = IPA_BYTES.length;
  return source;
};
function releaseCheck(world, edit) {
  const source = releaseSource();
  edit(source);
  world.scratch = mkdtempSync(join(tmpdir(), 'golpo-release-check-'));
  const assets = join(world.scratch, 'assets');
  const art = join(world.scratch, 'art');
  mkdirSync(assets);
  mkdirSync(art);
  writeFileSync(join(assets, 'golpo-open-1.4.0.ipa'), IPA_BYTES);
  writeFileSync(join(assets, 'SHA256SUMS'), `${createHash('sha256').update(IPA_BYTES).digest('hex')}  golpo-open-1.4.0.ipa\n`);
  // the first bytes of a PNG (signature, header chunk with the size): all the release check reads
  const png = (width, height) => {
    const b = Buffer.alloc(33);
    Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]).copy(b);
    b.writeUInt32BE(13, 8);
    b.write('IHDR', 12, 'latin1');
    b.writeUInt32BE(width, 16);
    b.writeUInt32BE(height, 20);
    return b;
  };
  writeFileSync(join(art, 'icon.png'), png(512, 512));
  writeFileSync(join(art, 'one.png'), png(1290, 2796));
  const file = join(world.scratch, 'source.json');
  writeFileSync(file, JSON.stringify(source));
  world.createFixtureRepo();
  const args = [CHECK, '--source', file, '--assets', assets, '--version', '1.4.0', '--art', art];
  // the same release with an untouched source passes, so a failure below is the edit's and nothing else
  const good = join(world.scratch, 'good.json');
  writeFileSync(good, JSON.stringify(releaseSource()));
  world.run(process.execPath, [CHECK, '--source', good, '--assets', assets, '--version', '1.4.0', '--art', art]);
  assert.equal(world.result.code, 0, `the unedited fixture must pass first\n${world.result.stdout}${world.result.stderr}`);
  world.run(process.execPath, args);
}
When("an entry's size differs from the asset size", function () {
  releaseCheck(this, (source) => { source.apps[0].versions[0].size = IPA_BYTES.length + 1; });
});
Then('the release check fails', function () {
  this.assertFailed();
  this.assertOutputContains('  FAIL  ');
  if (this.expectedProblem) this.assertOutputContains(this.expectedProblem);
});
When('a generated source lacks any required field', function () {
  releaseCheck(this, (source) => { delete source.apps[0].versions[0].size; });
});
Then('the release check fails and names the field', function () {
  this.assertFailed();
  this.assertOutputContains('schema $.apps[0].versions[0].size: is required but missing');
});

// OPN-312: the real steps of the scenarios the earlier tasks made true. Shared helpers first.
const RELEASE_DIR = join(repoRoot, 'tools/release');
const BASE_FILE = join(RELEASE_DIR, 'altstore/base.json');
const GUIDE = readFileSync(join(repoRoot, 'docs/installing-open.md'), 'utf8');
const baseSource = () => JSON.parse(readFileSync(BASE_FILE, 'utf8'));
const notes = (version) => `Notes of ${version}`;
const entry = (version, extra = {}) => ({ version, size: 1000, date: '2026-02-03T04:05:06Z', notes: notes(version), ...extra });
const versionsOf = (source) => source.apps[0].versions.map((v) => v.version);
const cleanups = [];
After(function () {
  while (cleanups.length) cleanups.pop()();
});
const temp = (prefix) => {
  const dir = mkdtempSync(join(tmpdir(), prefix));
  cleanups.push(() => rmSync(dir, { recursive: true, force: true }));
  return dir;
};
/** The text of one `### heading` of the iPhone part (part 8) of the install guide, up to the next heading. */
function guideSection(heading) {
  const start = GUIDE.indexOf(`### ${heading}\n`);
  assert.ok(start >= 0, `docs/installing-open.md has no "### ${heading}" part`);
  const rest = GUIDE.slice(start + heading.length + 5);
  const next = rest.search(/^#{2,3} /m);
  return next < 0 ? rest : rest.slice(0, next);
}
const flat = (text) => text.replace(/\s+/g, ' ');

// --- Unsigned IPA from the release run (tools/release/make-ipa.sh on stand-in tools, then ipa-check.mjs)
When('the release run builds iOS', function () {
  const fixture = createIpaCommandFixture();
  cleanups.push(() => fixture.cleanup());
  spawnSync('git', ['init', '-q'], { cwd: fixture.root });
  this.ipaRun = runIpaCommand(fixture, ['v1.4.0']);
  this.ipaFixture = fixture;
  assert.equal(this.ipaRun.code, 0, `make-ipa.sh failed:\n${this.ipaRun.out}`);
});
Then('it produces `golpo-open-<version>.ipa` that contains no signing identity or provisioning profile', function () {
  const file = join(this.ipaFixture.out, 'golpo-open-1.4.0.ipa');
  assert.ok(existsSync(file), `no ${file}`);
  assert.equal(ipaName('1.4.0'), 'golpo-open-1.4.0.ipa');
  const names = readZip(readFileSync(file)).entries.map((e) => e.name);
  assert.ok(names.length > 10, 'the IPA holds the app and its extension');
  assert.ok(names.every((n) => n.startsWith('Payload/')));
  const signing = names.filter((n) => /_CodeSignature|embedded\.mobileprovision|\.p12$|\.cer$|\.mobileprovision$/.test(n));
  assert.deepEqual(signing, [], 'no signing artefact in the IPA');
  assert.match(this.ipaRun.out, /ipa-check: PASS/);
  // the real check, on the real file, finds no signing identity either
  const r = checkIpa({ ipa: file, version: { name: '1.4.0', code: '1040099' }, root: repoRoot });
  assert.deepEqual(r.problems, []);
});
When("the IPA's bundle id does not end in `.open`", function () {
  const dir = temp('golpo-ipa-bundle-id-');
  const app = writeApp(dir, { appId: 'me.nafiulis.golpo' });
  const ipa = join(dir, 'golpo-open.ipa');
  writeFileSync(ipa, packApp(app, 'Runner.app'));
  // the real command line of the check (`make release-ios-open` runs it on the finished IPA)
  this.run(process.execPath, [join(RELEASE_DIR, 'ipa-check.mjs'), '--ipa', ipa, '--name', '0.0.1-rc.1', '--code', '101', '--root', repoRoot]);
  this.expectedProblem = 'does not end in .open';
});

// --- AltStore source: release candidates, new versions, history (altstore.mjs on the committed base)
When(/^a pre-release \(`-rc\.n`\) is published$/, function () {
  const before = addVersion(baseSource(), entry('1.4.0'));
  this.before = JSON.stringify(before);
  this.refusal = null;
  try {
    addVersion(before, entry('1.5.0-rc.1'));
  } catch (error) {
    if (!(error instanceof AltstoreError)) throw error;
    this.refusal = error.message;
  }
  this.after = this.before;
});
Then('the source is unchanged and the IPA exists only as a GitHub release asset', function () {
  assert.match(this.refusal ?? '', /release candidate.*never listed/, 'the generator refuses to list a release candidate');
  assert.equal(this.after, this.before);
  // the release run still names an IPA for the pre-release: it is a release asset, not a source entry
  assert.equal(ipaName('1.5.0-rc.1'), 'golpo-open-1.5.0-rc.1.ipa');
  assert.ok(!JSON.parse(this.before).apps[0].versions.some((v) => /rc/.test(v.version)));
});
When('a new stable release is published', function () {
  this.published = addVersion(addVersion(baseSource(), entry('1.4.0')), entry('1.5.0'));
});
Then('the source lists the new version first with a download URL to its IPA', function () {
  assert.deepEqual(validateSource(this.published), []);
  const first = this.published.apps[0].versions[0];
  assert.equal(first.version, '1.5.0');
  assert.equal(first.downloadURL, assetUrl('1.5.0'));
  assert.match(first.downloadURL, /^https:\/\/github\.com\/[^/]+\/golpo-releases\/releases\/download\/v1\.5\.0\/golpo-open-1\.5\.0\.ipa$/);
  assert.deepEqual(versionsOf(this.published), ['1.5.0', '1.4.0']);
});
When('release 1.5.0 is added', function () {
  let source = baseSource();
  for (const v of ['1.2.0', '1.3.0', '1.4.0']) source = addVersion(source, entry(v));
  source = withdrawVersion(source, '1.2.0');
  this.earlier = source;
  this.published = addVersion(source, entry('1.5.0'));
});
Then('the entries for earlier non-withdrawn versions remain', function () {
  assert.deepEqual(versionsOf(this.published), ['1.5.0', '1.4.0', '1.3.0'], 'the withdrawn 1.2.0 stays out, the others stay');
  const old = this.earlier.apps[0].versions;
  assert.deepEqual(this.published.apps[0].versions.slice(1), old, 'the earlier entries are unchanged, field by field');
});

// --- Source content (the real IPA bytes: the size is the size of a stand-in IPA made by the packer)
When('the source is read after release 1.4.0', function () {
  const dir = temp('golpo-source-content-');
  const ipa = join(dir, 'golpo-open-1.4.0.ipa');
  writeFileSync(ipa, packApp(writeApp(dir, { shortVersion: '1.4.0', build: '1040099' }), 'Runner.app'));
  const source = join(dir, 'source.json');
  const r = spawnSync(process.execPath, [join(RELEASE_DIR, 'altstore.mjs'), 'add', '--version', '1.4.0', '--ipa', ipa, '--date', '2026-02-03T04:05:06Z', '--notes', 'Fixes a crash on import.', '--base', BASE_FILE, '--source', source], { encoding: 'utf8' });
  assert.equal(r.status, 0, r.stderr);
  this.ipaFile = ipa;
  this.source = JSON.parse(readFileSync(source, 'utf8'));
  this.ipaCheck = checkIpa({ ipa, version: { name: '1.4.0', code: '1040099' }, root: repoRoot });
});
Then('its newest entry has version, date, size equal to the IPA size, a download URL, minimum iOS 16.1 and notes', function () {
  assert.deepEqual(validateSource(this.source), []);
  const first = this.source.apps[0].versions[0];
  assert.equal(first.version, '1.4.0');
  assert.equal(first.buildVersion, '1040099');
  assert.equal(first.date, '2026-02-03T04:05:06Z');
  assert.equal(first.size, statSync(this.ipaFile).size);
  assert.equal(first.downloadURL, assetUrl('1.4.0'));
  assert.equal(first.minOSVersion, '16.1');
  assert.equal(first.localizedDescription, 'Fixes a crash on import.');
  // the IPA itself says the same minimum iOS version and passes the IPA check
  assert.equal(readVersionsEnv(repoRoot).IOS_MIN_VERSION, first.minOSVersion);
  assert.deepEqual(this.ipaCheck.problems, []);
  // the app's fixed fields
  const app = this.source.apps[0];
  for (const field of ['name', 'bundleIdentifier', 'developerName', 'localizedDescription', 'iconURL', 'tintColor']) assert.ok(typeof app[field] === 'string' && app[field] !== '', field);
  assert.ok(app.screenshotURLs.length >= 1);
});
When("the source's permission list is read", function () {
  this.permissions = baseSource().apps[0].appPermissions;
  this.declared = audit(repoRoot);
});
Then('it names each privacy usage and entitlement the app declares, in plain language', function () {
  assert.deepEqual(this.declared.findings, [], 'the iOS files declare nothing a free Apple ID refuses');
  assert.deepEqual(checkListed(this.permissions, repoRoot), [], 'the list is exactly what the entitlement files and Info.plist files declare');
  assert.deepEqual(Object.keys(this.permissions.privacy).sort(), Object.keys(this.declared.privacy).sort());
  assert.ok(Object.keys(this.permissions.privacy).length > 0, 'the app declares at least the speech recognition usage');
  for (const [key, text] of Object.entries(this.permissions.privacy)) {
    assert.ok(text.length >= 30 && /\s/.test(text) && !text.includes(key) && !/\$\(|\$\{/.test(text), `${key}: "${text}" is not a plain sentence`);
  }
  for (const e of this.permissions.entitlements) assert.ok(!/^com\.apple\./.test(e), `${e} is a raw key, not a plain sentence`);
});

// --- The guide (docs/installing-open.md, part 8)
When('a reader follows the guide', function () {
  this.refresh = flat(guideSection('Refreshing: every seven days'));
  this.limits = flat(guideSection('What a free Apple ID limits'));
});
Then('it states the 7-day refresh, the active app limit and what happens when a refresh is missed', function () {
  assert.match(this.refresh, /expires after seven days/);
  assert.match(this.refresh, /AltStore \*\*refreshes\*\* the app/);
  assert.match(this.refresh, /If a refresh is missed\*\*, the app stops opening once the seven days pass/);
  assert.match(this.refresh, /Refresh All/);
  assert.match(this.limits, /Three apps at a time/);
  assert.match(this.limits, /only three sideloaded apps can be active at a time/);
  assert.match(this.limits, /Ten app ids a week/);
});
When('the install guide is read', function () {
  this.table = flat(guideSection('What is not on the iPhone'));
  this.rows = [...guideSection('What is not on the iPhone').matchAll(/^\| (.+) \| (.+) \| (.+) \|$/gm)].map((m) => m.slice(1, 4).map((c) => c.trim())).filter(([a]) => a !== 'Feature' && !/^-+$/.test(a));
});
Then('it lists each feature unavailable or reduced when sideloaded and why', function () {
  const byFeature = Object.fromEntries(this.rows.map(([feature, onIphone, why]) => [feature, { onIphone, why }]));
  for (const feature of ['Push notifications (from a server)', 'Finding devices on your home network', 'Chromecast', 'AirPlay', 'CarPlay']) {
    assert.ok(byFeature[feature], `the table does not list ${feature}`);
    assert.ok(byFeature[feature].onIphone.length > 0 && byFeature[feature].why.length >= 20, `${feature}: a status and a reason are needed`);
  }
  assert.match(byFeature.CarPlay.onIphone, /Not available/);
  // the Live Activity, the one reduced feature of the app itself, has its own part that says what is lost and why
  const live = flat(guideSection('The lock screen progress of downloads (the Live Activity)'));
  assert.match(live, /AltStore and SideStore may leave it out when your account has no room for it/);
  assert.match(live, /\*\*Without\*\* it: no progress on the lock screen or in the Dynamic Island/);
});
When('the guide is searched for SideStore', function () {
  this.sideStore = flat(guideSection('SideStore'));
  this.mentions = GUIDE.split('\n').filter((l) => /SideStore/.test(l));
});
Then('it says the same source may work but is not tested or supported', function () {
  assert.match(this.sideStore, /the same source may work in SideStore\. It is not tested and not supported\./);
  assert.ok(this.mentions.length >= 3);
});

// --- The files of the iOS project and the source (the real entitlement and property list files)
When('the open IPA\'s entitlements are inspected', function () {
  this.audit = audit(repoRoot);
});
Then('none is required for core features and none depends on remote push', function () {
  assert.deepEqual(this.audit.findings, [], 'every entitlement and Info.plist setting is one a personal account can hold');
  assert.deepEqual(this.audit.entitlements, [], 'the app declares no entitlement at all');
  const keys = this.audit.capabilities.map((c) => c.what).join('\n');
  assert.ok(!/aps-environment|remote-notification|voip|push/i.test(keys), keys);
  assert.ok(this.audit.capabilities.every((c) => c.freeAccount), 'every declared capability works with a free Apple ID');
});
When('the source description and the IPA entitlements are inspected', function () {
  const source = addVersion(baseSource(), entry('1.4.0'));
  this.sourceText = JSON.stringify(source);
  this.audit = audit(repoRoot);
  this.iosFiles = [
    'app/ios/Runner/Info.plist',
    'app/ios/GolpoDownloadsActivity/Info.plist',
    'app/ios/Runner.xcodeproj/project.pbxproj',
  ].map((f) => readFileSync(join(repoRoot, f), 'utf8'));
});
Then('CarPlay does not appear', function () {
  assert.ok(!/car\s*play|CPTemplate|CPNowPlaying|com\.apple\.developer\.carplay/i.test(this.sourceText), 'the source mentions CarPlay');
  for (const text of this.iosFiles) assert.ok(!/car\s*play|CPTemplateApplicationScene|com\.apple\.developer\.carplay/i.test(text), 'an iOS project file mentions CarPlay');
  assert.ok(!this.audit.entitlements.some((e) => /carplay/i.test(e)));
  assert.ok(!this.audit.capabilities.some((c) => /carplay/i.test(c.what)));
});
When('the source is parsed', function () {
  this.source = addVersion(baseSource(), entry('1.4.0'));
});
Then('it lists exactly one app with the open bundle id', function () {
  const { APP_ID, APP_ID_OPEN } = readVersionsEnv(repoRoot);
  assert.equal(this.source.apps.length, 1);
  assert.equal(this.source.apps[0].bundleIdentifier, APP_ID_OPEN);
  assert.ok(APP_ID_OPEN.endsWith('.open'));
  const text = JSON.stringify(this.source);
  assert.ok(!text.includes(`"${APP_ID}"`), 'the store bundle id is not in the source');
  assert.ok(!/apps\.apple\.com|itunes\.apple\.com|app store|testflight/i.test(text), 'the source mentions an App Store listing');
});
