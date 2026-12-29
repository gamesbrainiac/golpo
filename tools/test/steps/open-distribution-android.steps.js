import { join, basename, dirname } from 'node:path';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { existsSync, mkdirSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { After, Given, Then, When } from '@cucumber/cucumber';
import { FINGERPRINT_FILE, SHIPPED_ABIS, checkAndroidOpen, readApkFacts } from '../../release/android-open-check.mjs';
import { ABIS, AssetError, apkNames, assetName, checkChecksums, generateChecksums, ipaName, stageAssets } from '../../release/assets.mjs';
import { createCommandFixture, runCommand, tempDir, writeFour, writeManifestDump, writeRoot, writeSdk } from '../../release/test/android-open-fixture.mjs';
import { STEPS, runPrepare } from '../../release/prepare.mjs';
import { createPrepareRepo, startFakeApi } from '../../release/test/prepare-fixture.mjs';
import { createPublishFixture, startFakeGitHub, withRelease } from '../../release/test/publish-fixture.mjs';
import { createSignFixture, keyNeedles, leaksIn, runSign, signArgs } from '../../release/test/sign-apk-fixture.mjs';
import { getJson, latestOf, plannedRelease, publishedAssets, startFakeReleasesApi } from '../../release/test/updater-compat-model.mjs';

// Real steps (OPN-202): the version numbering scenarios drive tools/release/version.mjs.
const versionTool = join(import.meta.dirname, '..', '..', 'release', 'version.mjs');
const versionFor = (world, flavour, args) => world.run(process.execPath, [versionTool, ...args], { env: { GOLPO_FLAVOUR: flavour } });


// Steps of the @open-distribution-android @tooling scenarios. OPN-201 wrote every step as a stub; the implementing
// tasks and OPN-214 made the steps of the scenarios that are true real (below), and each scenario that is not true yet
// keeps its @wip tag with the task that will make it true. A stub that is left fails with "pending (<task>)" and says
// which task replaces it. Cucumber matches a step by its text whatever its keyword, so each text is registered once.
// What a step checks is what the tools of tools/release do on throwaway fixtures: no network beyond 127.0.0.1, no real
// key, no real release.

const stub = (task, text, pattern) => Given(new RegExp(pattern), () => {
  throw new Error(`pending (${task}): ${text}`);
});

// Not true yet: the notes are drafted from the commits since the last release (OPN-407).
stub('OPN-407', "its notes list the user-visible changes since the previous release and the fingerprint", "^its notes list the user-visible changes since the previous release and the fingerprint$");
stub('OPN-407', "only chores changed since the previous release", "^only chores changed since the previous release$");
stub('OPN-407', "the notes say \"Maintenance release\" and still list the fingerprint", "^the notes say \"Maintenance release\" and still list the fingerprint$");
// Not true yet: the releases repository and its scan (OPN-502).
stub('OPN-502', "the secret scanner runs over both repositories", "^the secret scanner runs over both repositories$");
stub('OPN-502', "it finds no keystore or key password", "^it finds no keystore or key password$");
// Owner-run: a device without Google Play services; the scenario is tagged @owner-run and no agent or CI run executes it.
stub('owner-run on a device', "the open app starts on a device without Google Play services", "^the open app starts on a device without Google Play services$");
stub('owner-run on a device', "it launches without errors and playback and downloads work", "^it launches without errors and playback and downloads work$");

// ---------------------------------------------------------------------------------------------------------------------
// Real steps (OPN-214). Shared helpers first.
const root = join(import.meta.dirname, '..', '..', '..');
const guide = readFileSync(join(root, 'docs', 'installing-open.md'), 'utf8');
const RELEASE_FP = 'ab'.repeat(32); // a made-up fingerprint of a test run
const OTHER_FP = 'cd'.repeat(32);
const colons = (hex) => hex.match(/../g).join(':').toUpperCase();
const signedBy = (hex) => `V2 Signer: certificate DN: CN=Golpo Open Test Release\nV2 Signer: certificate SHA-256 digest: ${hex}\n`;
const cleanups = [];
After(async function () {
  while (cleanups.length) await cleanups.pop()();
});
const temp = (prefix) => {
  const dir = tempDir(prefix);
  cleanups.push(() => rmSync(dir, { recursive: true, force: true }));
  return dir;
};

/** The guide's updater patterns (the table of the "third-party updater" part): [{ abi, pattern }]. */
const guidePatterns = () => [...guide.matchAll(/^\| (\S+) \| `(\^golpo-open-[^`]+)` \|$/gm)].map((m) => ({ abi: m[1], pattern: new RegExp(m[2]) }));

/** The text of one `## n.` part of the guide. */
const guidePart = (n) => {
  const m = new RegExp(`^## ${n}\\. [^\\n]*\\n([\\s\\S]*?)(?=^## \\d+\\. |^## How the commands)`, 'm').exec(guide);
  assert.ok(m, `part ${n} of docs/installing-open.md`);
  return m[1];
};

/** The release check on four stand-in APKs in a temp folder: { check(mode), apks, root, out }. */
function apkRelease({ fingerprint, signer, differing = {}, prefix = 'PLACEHOLDER-DEBUG-SIGNED-', dump = {} } = {}) {
  const base = temp('golpo-open-214-');
  const repo = join(base, 'root');
  const sdk = writeSdk(join(base, 'sdk'));
  writeRoot(repo);
  if (fingerprint !== undefined) {
    mkdirSync(dirname(join(repo, FINGERPRINT_FILE)), { recursive: true });
    writeFileSync(join(repo, FINGERPRINT_FILE), `# made up by a test run\n${fingerprint}\n`);
  }
  const overrides = {};
  for (const abi of ['universal', ...SHIPPED_ABIS]) overrides[abi] = { signer: differing[abi] ?? signer };
  const out = join(base, 'out');
  mkdirSync(out);
  const apks = writeFour(out, { overrides, prefix });
  const env = { ...process.env, ANDROID_HOME: sdk, ANDROID_SDK_ROOT: '', GOLPO_MANIFEST_DUMP: writeManifestDump(join(base, 'dump.txt'), dump) };
  return {
    base, root: repo, out, apks, env,
    check: (mode) => checkAndroidOpen({ apks, version: { name: '0.0.1-rc.1', code: 101 }, root: repo, env, mode }),
  };
}

// --- Compatible with third-party updaters (OPN-213 made the structure, OPN-212 the guide's patterns)
const releasesApi = async (world, releases) => {
  const api = await startFakeReleasesApi(releases);
  cleanups.push(() => api.close());
  world.api = api;
  return api;
};

When(/^an updater filters assets by the pattern in the guide$/, async function () {
  const api = await releasesApi(this, [plannedRelease('1.5.0', { id: 1, createdAt: '2026-12-01T10:00:00Z' })]);
  this.patterns = guidePatterns();
  this.latest = (await getJson(`${api.base}/latest`)).body;
});

Then(/^it selects exactly one APK for a device ABI or the universal APK$/, function () {
  assert.deepEqual(this.patterns.map((r) => r.abi).sort(), [...ABIS].sort(), 'the guide has one pattern for each ABI and the universal APK');
  assert.deepEqual(this.latest.assets.map((a) => a.name).sort(), publishedAssets('1.5.0').sort(), 'the release holds its assets');
  const picked = this.patterns.map(({ abi, pattern }) => {
    const hits = this.latest.assets.filter((a) => pattern.test(a.name));
    assert.equal(hits.length, 1, `${abi}: ${hits.map((h) => h.name).join(', ') || 'none'}`);
    assert.equal(hits[0].name, assetName('1.5.0', abi));
    return hits[0].name;
  });
  assert.equal(new Set(picked).size, ABIS.length, 'a different APK for each');
});

When(/^a pre-release exists newer than the last stable release$/, async function () {
  const api = await releasesApi(this, [
    plannedRelease('1.5.0', { id: 1, createdAt: '2026-12-01T10:00:00Z' }),
    plannedRelease('1.6.0-rc.1', { id: 2, createdAt: '2026-12-10T10:00:00Z' }),
  ]);
  this.all = (await getJson(`${api.base}?as=owner`)).body;
  this.latest = await getJson(`${api.base}/latest`);
});

Then(/^the repository's "latest release" still points to the stable release$/, function () {
  assert.equal(this.all[0].tag_name, 'v1.6.0-rc.1', 'the pre-release is the newest release');
  assert.equal(this.all[0].prerelease, true);
  assert.equal(this.latest.status, 200);
  assert.equal(this.latest.body.tag_name, 'v1.5.0');
  assert.equal(this.latest.body.prerelease, false);
});

// --- Declared Play services dependencies (OPN-204 checks them, OPN-211 degrades Cast)
When(/^the release check inspects the open APK's declared libraries$/, function () {
  this.release = apkRelease();
  this.checked = this.release.check('placeholder');
  // The same check on a manifest that requires Google Play services, so that a pass is not the only thing it can say.
  this.bad = apkRelease({ dump: { required: true } }).check('placeholder');
});

Then(/^every Play services dependency is optional and listed with the feature that needs it$/, function () {
  assert.deepEqual(this.checked.problems, []);
  assert.ok(
    this.checked.notes.some((n) => n.startsWith('Play services: nothing required') && n.includes('play-services-cast-framework (Cast)')),
    this.checked.notes.join('\n'),
  );
  assert.ok(this.bad.problems.some((p) => p.includes('the manifest requires com.google.android.gms')), 'a required dependency is a problem');
});

// --- Install instructions (OPN-212)
When(/^a reader follows the guide on a fresh device$/, function () {
  this.part = guidePart(4);
});

Then(/^the guide names the setting to allow installs from the chosen app and how to revoke it afterwards$/, function () {
  assert.match(this.part, /Install unknown apps/);
  assert.match(this.part, /switch on \*\*Allow from this source\*\* for that one app \(your browser or your file manager\)/i);
  assert.match(this.part, /Settings, then Apps, then Special app access, then\s+\*\*Install unknown apps\*\*/);
  const revoke = /\*\*Now take the permission away again\.\*\*[^]*?switch \*\*Allow from this source\*\* off/.exec(this.part);
  assert.ok(revoke, 'the guide says how to take the permission away');
  assert.ok(revoke.index > this.part.indexOf('Allow from this source'), 'revoking comes after allowing');
});

When(/^the documented checksum commands are run$/, function () {
  const r = spawnSync(process.execPath, [join(root, 'tools', 'docs-check', 'docs-check.mjs'), 'docs/installing-open.md'], { cwd: root, encoding: 'utf8', timeout: 120_000 });
  this.result = { code: r.status ?? -1, stdout: r.stdout ?? '', stderr: r.stderr ?? '' };
});

Then(/^they succeed for a published release$/, function () {
  // The release is the practice release of the release tests (stand-in APKs, a real SHA256SUMS signed with a throwaway key).
  this.assertExitCode(0);
  this.assertOutputContains('docs-check: PASS');
  assert.match(this.result.stdout, /PASS docs\/installing-open\.md block \d+ line \d+\n/, 'a block that checks a checksum and a signature ran');
  assert.match(this.result.stdout, /PASS docs\/installing-open\.md block \d+ line \d+ \(expect-exit=1, got 1\)/, 'and the same check fails on a changed file');
  assert.ok(guide.includes('shasum -a 256 -c') && guide.includes('ssh-keygen -Y verify'));
});

// --- Signing key custody (OPN-205, OPN-207)
const signed = (world) => {
  if (!world.signing) {
    world.signing = createSignFixture();
    cleanups.push(() => world.signing.cleanup());
  }
  return world.signing;
};

When(/^a signing run is inspected$/, function () {
  const f = signed(this);
  this.signRun = runSign(f);
  this.signCalls = f.calls();
});

Then(/^the log shows no key material or password and shows only the certificate fingerprint$/, function () {
  const f = this.signing;
  const { out } = this.signRun;
  assert.equal(this.signRun.code, 0, out);
  assert.ok(out.includes(`the published one, SHA-256 ${colons(f.key.sha256)}`), 'the certificate fingerprint is shown');
  const needles = [['password', Buffer.from(f.key.password)], ...keyNeedles(f.key)];
  for (const [what, needle] of needles) assert.ok(!Buffer.from(out).includes(needle), `${what} in the log`);
  assert.deepEqual(leaksIn(f.base, needles), [], 'no key or password in any file the run left');
  assert.doesNotMatch(out, /THROWAWAY|madeup|whoever/, 'nothing else about the key');
  for (const c of this.signCalls.filter((x) => x.tool === 'apksigner' && x.args[0] === 'sign')) {
    assert.ok(!c.args.join(' ').includes(f.key.password), 'the password is never an argument');
  }
});

When(/^a command or job other than the publish run the owner starts executes$/, function () {
  const f = signed(this);
  const before = f.calls().length;
  // A job has the key file nowhere and no terminal; run it with the keystore of the fixture present but no password handed over.
  const r = spawnSync('bash', signArgs(f), { cwd: f.base, encoding: 'utf8', input: '', env: f.env });
  this.jobRun = { code: r.status, out: (r.stdout ?? '') + (r.stderr ?? '') };
  this.callsDuring = f.calls().slice(before);
  const noKey = spawnSync('bash', [signArgs(f)[0], 'v0.0.1-rc.1'], { cwd: f.base, encoding: 'utf8', input: '', env: { PATH: f.env.PATH } });
  this.noKeyRun = { code: noKey.status, out: (noKey.stdout ?? '') + (noKey.stderr ?? '') };
});

Then(/^the signing step cannot read the key$/, function () {
  const f = this.signing;
  assert.notEqual(this.jobRun.code, 0, this.jobRun.out);
  assert.match(this.jobRun.out, /no terminal to ask for the password on/);
  assert.deepEqual(this.callsDuring, [], 'neither keytool nor apksigner was started, so the key was never opened');
  assert.ok(!existsSync(f.signed), 'nothing was signed');
  assert.notEqual(this.noKeyRun.code, 0, this.noKeyRun.out);
  assert.ok(!Buffer.from(this.jobRun.out).includes(Buffer.from(f.key.password)));
});

// --- Stable signing certificate (OPN-204)
When(/^the release check reads an APK's certificate$/, function () {
  this.release = apkRelease({ fingerprint: colons(RELEASE_FP), signer: signedBy(RELEASE_FP) });
  this.checked = this.release.check('release');
});

Then(/^its fingerprint equals the published one$/, function () {
  assert.deepEqual(this.checked.problems, []);
  assert.equal(this.checked.publishable, true);
  assert.ok(this.checked.notes.some((n) => n.includes(`signed with the published certificate ${colons(RELEASE_FP)}`)), this.checked.notes.join('\n'));
});

When(/^an APK is signed with a different key$/, function () {
  this.release = apkRelease({ fingerprint: colons(RELEASE_FP), signer: signedBy(RELEASE_FP), differing: { 'armeabi-v7a': signedBy(OTHER_FP) }, prefix: '' });
  this.checked = this.release.check('release');
  // What the publish run does first: name the files and make SHA256SUMS, which runs this same check.
  this.sumsDir = this.release.out;
  writeFileSync(join(this.sumsDir, ipaName('0.0.1-rc.1')), 'a stand-in IPA'); // required since task 4.6
  this.refusal = (() => {
    try {
      generateChecksums({ dir: this.sumsDir, version: '0.0.1-rc.1', root: this.release.root, env: this.release.env });
      return null;
    } catch (error) {
      return error;
    }
  })();
  this.expected = `armeabi-v7a.apk: signed with certificate ${colons(OTHER_FP)}, not the published ${colons(RELEASE_FP)}`;
});

// --- Stable versioned asset names and checksums (OPN-206)
const sumsFolder = (world, version = '1.4.0') => {
  const dir = temp('golpo-open-214-sums-');
  for (const name of [...apkNames(version), ipaName(version)]) writeFileSync(join(dir, name), `made-up bytes of ${name}`);
  generateChecksums({ dir, version, root: dir, check: () => ({ publishable: true, problems: [], notes: [], files: [] }) });
  world.sums = { dir, version };
  return dir;
};
const checksumTool = (dir) => {
  const tool = spawnSync('shasum', ['-a', '256', '-c', 'SHA256SUMS'], { cwd: dir, encoding: 'utf8' });
  return tool.error ? spawnSync('sha256sum', ['-c', 'SHA256SUMS'], { cwd: dir, encoding: 'utf8' }) : tool;
};

When(/^version 1\.4\.0 is released$/, function () {
  const src = temp('golpo-open-214-built-');
  const apks = ABIS.map((abi) => ({ abi, file: join(src, `${abi}.signed`) }));
  for (const a of apks) writeFileSync(a.file, `made-up bytes of ${a.abi}`);
  this.staged = stageAssets({ apks, version: '1.4.0', outDir: join(src, 'out') }).map((p) => basename(p));
});

Then(/^the universal APK is named `golpo-open-1\.4\.0-universal\.apk`$/, function () {
  assert.ok(this.staged.includes('golpo-open-1.4.0-universal.apk'), this.staged.join(', '));
  assert.deepEqual(this.staged, ABIS.map((abi) => `golpo-open-1.4.0-${abi}.apk`));
  assert.equal(assetName('1.4.0', 'universal'), 'golpo-open-1.4.0-universal.apk');
});

When(/^a user runs a checksum check of the downloaded APK against `SHA256SUMS`$/, function () {
  const dir = sumsFolder(this);
  // What the guide tells a user: the line of the downloaded APK, checked by the tool of the machine.
  const line = readFileSync(join(dir, 'SHA256SUMS'), 'utf8').split('\n').find((l) => l.endsWith('golpo-open-1.4.0-universal.apk'));
  assert.ok(line, 'SHA256SUMS lists the universal APK');
  const tool = spawnSync('shasum', ['-a', '256', '-c'], { cwd: dir, encoding: 'utf8', input: `${line}\n` });
  this.userCheck = tool.error ? spawnSync('sha256sum', ['-c'], { cwd: dir, encoding: 'utf8', input: `${line}\n` }) : tool;
  // The same check on an APK that was changed after the list was made.
  writeFileSync(join(dir, 'golpo-open-1.4.0-universal.apk'), 'changed');
  const bad = spawnSync('shasum', ['-a', '256', '-c'], { cwd: dir, encoding: 'utf8', input: `${line}\n` });
  this.changedCheck = bad.error ? spawnSync('sha256sum', ['-c'], { cwd: dir, encoding: 'utf8', input: `${line}\n` }) : bad;
});

Then(/^it matches$/, function () {
  assert.equal(this.userCheck.status, 0, this.userCheck.stdout + this.userCheck.stderr);
  assert.match(this.userCheck.stdout, /golpo-open-1\.4\.0-universal\.apk: OK/);
  assert.notEqual(this.changedCheck.status, 0, 'a changed file does not match');
});

When(/^an asset is attached that `SHA256SUMS` does not list$/, function () {
  const dir = sumsFolder(this);
  assert.equal(checksumTool(dir).status, 0);
  assert.deepEqual(checkChecksums({ dir, version: '1.4.0' }), [], 'the folder is fine before');
  writeFileSync(join(dir, 'provenance.json'), 'an asset made up for this test');
  this.problems = checkChecksums({ dir, version: '1.4.0' });
});

// "the release check fails and nothing is published" is shared by the wrong key and the missing checksum entry.
Then(/^the release check fails and nothing is published$/, function () {
  if (this.refusal !== undefined) {
    // Wrong key: the check says so, naming the file and both fingerprints, and no SHA256SUMS is made, so there is no set to sign or publish.
    assert.equal(this.checked.publishable, false);
    assert.ok(this.checked.problems.some((p) => p.includes(this.expected)), this.checked.problems.join('\n'));
    assert.ok(this.refusal instanceof AssetError, 'making SHA256SUMS is refused');
    assert.ok(this.refusal.problems.some((p) => p.includes(this.expected)));
    assert.ok(!existsSync(join(this.sumsDir, 'SHA256SUMS')), 'no SHA256SUMS exists');
  } else {
    // Asset not listed: the folder check names it.
    assert.ok(this.problems.length > 0, 'the folder check found a problem');
    assert.ok(this.problems.some((p) => p.includes('provenance.json') && p.includes('not listed')), this.problems.join('\n'));
  }
});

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

// Real steps (OPN-416): the release run is the `verify` step only (the build step has its own tests) of release-prepare on a fixture repository (slow commands
// replaced by stubs) against a fake releases API; one code repository without an APK (but with a test build of a push, which is no release), and one that carries an APK.
async function verifyRun(releases) {
  const repo = createPrepareRepo();
  const api = await startFakeApi({ releases });
  cleanups.push(async () => { repo.cleanup(); await api.close(); });
  let text = '';
  const result = await runPrepare({ root: repo.root, tag: 'v1.4.0', defaultBranch: 'main', codeRepo: 'owner/code', api: api.url, io: { write: (t) => { text += t; } }, steps: STEPS.filter((s) => s.id === 'verify') });
  return { result, text, api, repo };
}

When('the release run completes', async function () {
  this.cleanRun = await verifyRun([{ tag_name: 'v1.3.0', assets: [{ name: 'SHA256SUMS' }, { name: 'notes.md' }] }, { tag_name: 'test-71bc829d', prerelease: true, assets: [{ name: 'Golpo-Open-test-71bc829d.apk' }] }]);
  this.apkRun = await verifyRun([{ tag_name: 'v1.3.0', assets: [{ name: 'golpo-open-1.3.0-universal.apk' }] }]);
});

Then('no APK is attached to any release of the private code repository', function () {
  assert.equal(this.cleanRun.result.ok, true, this.cleanRun.text);
  assert.deepEqual(this.cleanRun.api.requests, ['/repos/owner/code/releases?per_page=100&page=1']);
  // and the check is real: a code repository that carries an APK stops the run before any slow step
  assert.equal(this.apkRun.result.ok, false);
  assert.match(this.apkRun.result.sentence, /carries an APK \(v1\.3\.0: golpo-open-1\.3\.0-universal\.apk\)/);
  assert.deepEqual(this.apkRun.repo.ran(), []);
});

// --- The publish run (OPN-409): the real command in a throwaway repository, against a fake GitHub on 127.0.0.1
const PUBLISH_TIMEOUT = { timeout: 180_000 };
const publishRun = async (world, tag) => {
  const f = createPublishFixture({ tag });
  cleanups.push(() => f.cleanup());
  world.github = await startFakeGitHub({ token: f.token, ...withRelease('1.3.2') });
  cleanups.push(() => world.github.close());
  const { error, out } = await f.run(world.github);
  assert.equal(error, null, out);
};

When(/^a release is published$/, PUBLISH_TIMEOUT, async function () {
  await publishRun(this, 'v1.4.0');
});

Then(/^its APK assets can be downloaded without signing in to GitHub$/, async function () {
  const { url, state } = this.github;
  const release = state.releases.find((r) => r.tag_name === 'v1.4.0');
  for (const name of apkNames('1.4.0')) {
    const answer = await fetch(`${url}/web/gamesbrainiac/golpo-releases/releases/download/v1.4.0/${name}`);
    assert.equal(answer.status, 200, name);
    assert.deepEqual(Buffer.from(await answer.arrayBuffer()), release.assets.find((a) => a.name === name).data, name);
  }
  assert.ok(this.github.requests.filter((r) => r.line.startsWith('GET /web/')).every((r) => r.authorization === null), 'nobody signed in');
});

When(/^tag `v1\.5\.0-rc\.1` is released$/, PUBLISH_TIMEOUT, async function () {
  await publishRun(this, 'v1.5.0-rc.1');
});

Then(/^the GitHub Release is marked as a pre-release and the in-app update check ignores it$/, function () {
  const { state } = this.github;
  const release = state.releases.find((r) => r.tag_name === 'v1.5.0-rc.1');
  assert.deepEqual([release.draft, release.prerelease], [false, true]);
  // the app asks for releases/latest only (app/lib/features/updates/update_checker.dart), and GitHub never answers that with a pre-release
  const checker = readFileSync(join(root, 'app/lib/features/updates/update_checker.dart'), 'utf8');
  assert.match(checker, /Uri\.https\(releasesApiHost, '\/repos\/\$_repo\/releases\/latest'\)/);
  assert.equal(latestOf(state.releases).tag_name, 'v1.3.2');
  assert.ok(!Object.keys(state.commits.at(-1).files).includes('altstore/source.json'), 'and AltStore does not list it');
});
