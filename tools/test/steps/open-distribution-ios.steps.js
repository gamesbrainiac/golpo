import { createHash } from 'node:crypto';
import { copyFileSync, mkdirSync, mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import assert from 'node:assert/strict';
import { Given, Then, When } from '@cucumber/cucumber';
import { repoRoot } from '../support/author-docs.js';

// Steps of the @open-distribution-ios @tooling scenarios (task OPN-301). Every step here is a stub that
// fails with "pending (OPN-312)": the implementing tasks of add-open-distribution (OPN-302 to OPN-311 and
// OPN-313) replace the stub of each step they need with a real one, and OPN-312 removes the @wip tags of
// the scenarios that then pass. Cucumber matches a step by its text whatever its keyword, so each text is
// registered once.

const stub = (text, pattern) => Given(new RegExp(pattern), () => {
  throw new Error(`pending (OPN-312): ${text}`);
});

stub("the release run builds iOS", "^the release run builds iOS$");
stub("it produces `golpo-open-<version>.ipa` that contains no signing identity or provisioning profile", "^it produces `golpo-open-<version>\\.ipa` that contains no signing identity or provisioning profile$");
stub("the IPA's bundle id does not end in `.open`", "^the IPA's bundle id does not end in `\\.open`$");
stub("the source address is requested after a release", "^the source address is requested after a release$");
stub("it returns valid JSON over HTTPS without authentication", "^it returns valid JSON over HTTPS without authentication$");
stub("a pre-release (`-rc.n`) is published", "^a pre-release \\(`-rc\\.n`\\) is published$");
stub("the source is unchanged and the IPA exists only as a GitHub release asset", "^the source is unchanged and the IPA exists only as a GitHub release asset$");
stub("a new stable release is published", "^a new stable release is published$");
stub("the source lists the new version first with a download URL to its IPA", "^the source lists the new version first with a download URL to its IPA$");
stub("the source is read after release 1.4.0", "^the source is read after release 1\\.4\\.0$");
stub("its newest entry has version, date, size equal to the IPA size, a download URL, minimum iOS 16.1 and notes", "^its newest entry has version, date, size equal to the IPA size, a download URL, minimum iOS 16\\.1 and notes$");
stub("the source's permission list is read", "^the source's permission list is read$");
stub("it names each privacy usage and entitlement the app declares, in plain language", "^it names each privacy usage and entitlement the app declares, in plain language$");
stub("release 1.5.0 is added", "^release 1\\.5\\.0 is added$");
stub("the entries for earlier non-withdrawn versions remain", "^the entries for earlier non-withdrawn versions remain$");
stub("a reader follows the guide", "^a reader follows the guide$");
stub("it states the 7-day refresh, the active app limit and what happens when a refresh is missed", "^it states the 7-day refresh, the active app limit and what happens when a refresh is missed$");
stub("the iOS build check builds a simulator app with the extension target removed", "^the iOS build check builds a simulator app with the extension target removed$");
stub("the app launches and the extension-absent journey passes", "^the app launches and the extension-absent journey passes$");
stub("the install guide is read", "^the install guide is read$");
stub("it lists each feature unavailable or reduced when sideloaded and why", "^it lists each feature unavailable or reduced when sideloaded and why$");
stub("the open IPA's entitlements are inspected", "^the open IPA's entitlements are inspected$");
stub("none is required for core features and none depends on remote push", "^none is required for core features and none depends on remote push$");
stub("the source description and the IPA entitlements are inspected", "^the source description and the IPA entitlements are inspected$");
stub("CarPlay does not appear", "^CarPlay does not appear$");
stub("the guide is searched for SideStore", "^the guide is searched for SideStore$");
stub("it says the same source may work but is not tested or supported", "^it says the same source may work but is not tested or supported$");
stub("the source is parsed", "^the source is parsed$");
stub("it lists exactly one app with the open bundle id", "^it lists exactly one app with the open bundle id$");
stub("the extension is installed", "^the extension is installed$");
stub("download progress appears as a Live Activity", "^download progress appears as a Live Activity$");
stub("the app is sent to the background during playback", "^the app is sent to the background during playback$");
stub("audio continues and lock-screen controls respond", "^audio continues and lock-screen controls respond$");
stub("a download is running and the app is backgrounded", "^a download is running and the app is backgrounded$");
stub("it continues or resumes without losing progress", "^it continues or resumes without losing progress$");
stub("a reader follows the guide on a fresh device with AltStore", "^a reader follows the guide on a fresh device with AltStore$");
stub("the steps lead to the app installed from the source", "^the steps lead to the app installed from the source$");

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
});
When('a generated source lacks any required field', function () {
  releaseCheck(this, (source) => { delete source.apps[0].versions[0].size; });
});
Then('the release check fails and names the field', function () {
  this.assertFailed();
  this.assertOutputContains('schema $.apps[0].versions[0].size: is required but missing');
});
