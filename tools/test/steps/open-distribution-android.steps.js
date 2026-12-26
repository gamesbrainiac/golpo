import { join } from 'node:path';
import assert from 'node:assert/strict';
import { readdirSync } from 'node:fs';
import { Given } from '@cucumber/cucumber';
import { readApkFacts, SHIPPED_ABIS } from '../../release/android-open-check.mjs';
import { createCommandFixture, runCommand } from '../../release/test/android-open-fixture.mjs';

// Real steps (OPN-202): the version numbering scenarios drive tools/release/version.mjs.
const versionTool = join(import.meta.dirname, '..', '..', 'release', 'version.mjs');
const versionFor = (world, flavour, args) => world.run(process.execPath, [versionTool, ...args], { env: { GOLPO_FLAVOUR: flavour } });


// Steps of the @open-distribution-android @tooling scenarios (task OPN-201). Every step here is a stub that
// fails with "pending (OPN-214)": the implementing tasks of add-open-distribution (OPN-202 to OPN-213)
// replace the stub of each step they need with a real one, and OPN-214 removes the @wip tags of the
// scenarios that then pass. Cucumber matches a step by its text whatever its keyword, so each text is
// registered once.

const stub = (text, pattern) => Given(new RegExp(pattern), () => {
  throw new Error(`pending (OPN-214): ${text}`);
});

stub("an updater filters assets by the pattern in the guide", "^an updater filters assets by the pattern in the guide$");
stub("it selects exactly one APK for a device ABI or the universal APK", "^it selects exactly one APK for a device ABI or the universal APK$");
stub("a pre-release exists newer than the last stable release", "^a pre-release exists newer than the last stable release$");
stub("the repository's \"latest release\" still points to the stable release", "^the repository's \"latest release\" still points to the stable release$");
stub("the release check inspects the open APK's declared libraries", "^the release check inspects the open APK's declared libraries$");
stub("every Play services dependency is optional and listed with the feature that needs it", "^every Play services dependency is optional and listed with the feature that needs it$");
stub("a reader follows the guide on a fresh device", "^a reader follows the guide on a fresh device$");
stub("the guide names the setting to allow installs from the chosen app and how to revoke it afterwards", "^the guide names the setting to allow installs from the chosen app and how to revoke it afterwards$");
stub("the documented checksum commands are run", "^the documented checksum commands are run$");
stub("they succeed for a published release", "^they succeed for a published release$");
stub("the open app starts on a device without Google Play services", "^the open app starts on a device without Google Play services$");
stub("it launches without errors and playback and downloads work", "^it launches without errors and playback and downloads work$");
stub("a release is published", "^a release is published$");
stub("its notes list the user-visible changes since the previous release and the fingerprint", "^its notes list the user-visible changes since the previous release and the fingerprint$");
stub("only chores changed since the previous release", "^only chores changed since the previous release$");
stub("the notes say \"Maintenance release\" and still list the fingerprint", "^the notes say \"Maintenance release\" and still list the fingerprint$");
stub("its APK assets can be downloaded without signing in to GitHub", "^its APK assets can be downloaded without signing in to GitHub$");
stub("the release run completes", "^the release run completes$");
stub("no APK is attached to any release of the private code repository", "^no APK is attached to any release of the private code repository$");
stub("the secret scanner runs over both repositories", "^the secret scanner runs over both repositories$");
stub("it finds no keystore or key password", "^it finds no keystore or key password$");
stub("a signing run is inspected", "^a signing run is inspected$");
stub("the log shows no key material or password and shows only the certificate fingerprint", "^the log shows no key material or password and shows only the certificate fingerprint$");
stub("a command or job other than the publish run the owner starts executes", "^a command or job other than the publish run the owner starts executes$");
stub("the signing step cannot read the key", "^the signing step cannot read the key$");
stub("the release check reads an APK's certificate", "^the release check reads an APK's certificate$");
stub("its fingerprint equals the published one", "^its fingerprint equals the published one$");
stub("an APK is signed with a different key", "^an APK is signed with a different key$");
stub("the release check fails and nothing is published", "^the release check fails and nothing is published$");
stub("version 1.4.0 is released", "^version 1\\.4\\.0 is released$");
stub("the universal APK is named `golpo-open-1.4.0-universal.apk`", "^the universal APK is named `golpo-open-1\\.4\\.0-universal\\.apk`$");
stub("a user runs a checksum check of the downloaded APK against `SHA256SUMS`", "^a user runs a checksum check of the downloaded APK against `SHA256SUMS`$");
stub("it matches", "^it matches$");
stub("an asset is attached that `SHA256SUMS` does not list", "^an asset is attached that `SHA256SUMS` does not list$");
stub("tag `v1.5.0-rc.1` is released", "^tag `v1\\.5\\.0-rc\\.1` is released$");
stub("the GitHub Release is marked as a pre-release and the in-app update check ignores it", "^the GitHub Release is marked as a pre-release and the in-app update check ignores it$");

Given(/^tag `v1\.4\.0` is released$/, function () {
  this.createFixtureRepo();
  this.builds = ['store', 'open'].map((flavour) => versionFor(this, flavour, ['v1.4.0']));
});

Given(/^the store and open Android builds have the same version name and version code$/, function () {
  const [store, open] = this.builds;
  assert.equal(store.code, 0, store.stderr);
  assert.equal(store.stdout, open.stdout);
  assert.equal(store.stdout, '1.4.0 1040099\n');
});

Given(/^a tag would produce a version code not greater than the highest ever released, withdrawn versions included$/, function () {
  this.createFixtureRepo();
  // 1.4.0 was released and later withdrawn: its ledger entry stays, so 1.3.9 and 1.4.0 are both too low.
  this.writeFile('checksums/1.4.0/SHA256SUMS', 'withdrawn\n');
  versionFor(this, 'open', ['v1.3.9', '--ledger', join(this.repoDir, 'checksums')]);
});

Given(/^the release fails before building$/, function () {
  this.assertExitCode(1);
  this.assertOutputContains('not greater than the highest released code 1040099');
});

// Real steps (OPN-203): `make release-android-open` against stand-in builds in a fixture (a fake flutter that writes stand-in
// APKs, a fake Android SDK); no real build runs inside the gate.
const placeholders = (world) => readdirSync(world.release.out).filter((n) => n.endsWith('.apk')).sort();
const releaseRun = (world, env = {}) => {
  world.release = createCommandFixture();
  world.repoDir = world.release.base; // removed after the scenario
  world.result = runCommand(world.release, ['v0.0.1-rc.1'], env);
  return world.result;
};

Given(/^the release assets are listed$/, function () {
  const r = releaseRun(this);
  assert.equal(r.code, 0, r.out);
  this.assets = placeholders(this);
});

Given(/^exactly one universal and three per-ABI APKs are present$/, function () {
  assert.equal(this.assets.length, 4, this.assets.join('\n'));
  assert.equal(this.assets.filter((n) => n.endsWith('-universal.apk')).length, 1);
  for (const abi of SHIPPED_ABIS) assert.equal(this.assets.filter((n) => n.endsWith(`-${abi}.apk`)).length, 1, abi);
});

Given(/^the release check reads the APKs and one differs in version code$/, function () {
  releaseRun(this, { FAKE_FAULT_ON: 'android-x64', FAKE_FAULT: JSON.stringify({ code: 999 }) });
});

Given(/^the release is not published$/, function () {
  assert.notEqual(this.result.code, 0, this.result.out);
  assert.match(this.result.out, /the APKs disagree on versionCode/);
  assert.deepEqual(placeholders(this), [], 'no APK is left to publish');
});

Given(/^the release check reads the APK manifest$/, function () {
  const r = releaseRun(this);
  assert.equal(r.code, 0, r.out);
  this.facts = placeholders(this).map((n) => readApkFacts(join(this.release.out, n), { env: { ...process.env, ANDROID_HOME: this.release.sdk, ANDROID_SDK_ROOT: '' } }));
});

Given(/^the minimum SDK is 26$/, function () {
  assert.equal(this.facts.length, 4);
  for (const f of this.facts) assert.equal(f.minSdk, '26', f.file);
  // and the command refuses a build whose minimum SDK is anything else
  this.release.cleanup();
  const bad = createCommandFixture();
  this.release = bad;
  this.repoDir = bad.base;
  const r = runCommand(bad, ['v0.0.1-rc.1'], { FAKE_FAULT_ON: 'android-arm', FAKE_FAULT: JSON.stringify({ minSdk: 24 }) });
  assert.notEqual(r.code, 0);
  assert.match(r.out, /minimum SDK is 24; it should be 26/);
});
