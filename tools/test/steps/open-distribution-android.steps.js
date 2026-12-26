import { join } from 'node:path';
import assert from 'node:assert/strict';
import { Given } from '@cucumber/cucumber';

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
stub("the release check reads the APK manifest", "^the release check reads the APK manifest$");
stub("the minimum SDK is 26", "^the minimum SDK is 26$");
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
stub("the release assets are listed", "^the release assets are listed$");
stub("exactly one universal and three per-ABI APKs are present", "^exactly one universal and three per-ABI APKs are present$");
stub("the release check reads the APKs and one differs in version code", "^the release check reads the APKs and one differs in version code$");
stub("the release is not published", "^the release is not published$");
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
