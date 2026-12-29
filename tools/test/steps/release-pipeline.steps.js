import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { cpSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { After, Given, Then, When } from '@cucumber/cucumber';
import { AttestationError, attest, attestBeforePublish } from '../../release/attest.mjs';
import { UNLISTED, apkNames, ipaName } from '../../release/assets.mjs';
import { expectedFiles } from '../../release/build-step.mjs';
import { IDENTITY_NAME, parseIdentity } from '../../release/provenance.mjs';
import { verifyCommand } from '../../release/release-signature.mjs';
import { allowedAssets, latestOf } from '../../release/release-structure.mjs';
import { createReadyFixture, RUN, TAG as SIGN_TAG, VERSION as SIGN_VERSION } from '../../release/test/provenance-fixture.mjs';
import { keyNeedles, leaksIn } from '../../release/test/sign-apk-fixture.mjs';
import { validateSource } from '../../release/schema/validate.mjs';
import { SOURCE, at, listedVersions, names, publishSituation, view, withdraw, withdrawalSituation } from '../support/release-publish.js';
import { ALL_GATES, STAGES, createRelease, node, snapshot } from '../support/release-run.js';

// Steps of the @release-pipeline @tooling scenarios. OPN-401 wrote them as stubs; OPN-414 made the steps of every
// scenario that the tools of tools/release make true real. They drive the real commands (release-prepare with its real
// steps and stand-in build stages, check-version, provenance and signing with a throwaway key made at run time,
// attest, assets, secrets-policy, the docker guard) on throwaway repositories and folders. No network beyond 127.0.0.1,
// no real key, no real release. The scenarios about `make release-publish` and `make release-withdraw` (not written yet:
// tasks 4.9 and 4.11) and the one about the documented dry run (task 4.13) stay deferred; their steps below are stubs
// that fail with the id of the task that replaces them. Cucumber matches a step by its text whatever its keyword, so
// each text is registered once.

const SLOW = { timeout: 180_000 };
const R = '/repos/gamesbrainiac/golpo-releases';
const here = import.meta.dirname;
const realRoot = join(here, '..', '..', '..');
const toolsDir = join(here, '..', '..');

const stub = (task, text) => Given(new RegExp(`^${text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}$`), () => {
  throw new Error(`pending (${task}): ${text}`);
});

After(async function () {
  for (const c of this.rpCleanups ?? []) await c();
  this.rpCleanups = [];
});

/** Makes a release situation of this scenario; it is removed after the scenario. */
async function release(world, options) {
  world.rr = await createRelease(options);
  (world.rpCleanups ??= []).push(world.rr.cleanup);
  return world.rr;
}
/** A signed-ready fixture (real throwaway keys made now, in a temporary folder). */
function signing(world) {
  world.fx = createReadyFixture();
  (world.rpCleanups ??= []).push(() => world.fx.cleanup());
  return world.fx;
}
const sha = (file) => createHash('sha256').update(readFileSync(file)).digest('hex');
const publicFiles = (dir) => readdirSync(dir).filter((n) => !UNLISTED.includes(n)).sort();

// ----------------------------------------------------------------------------------------------- Tag-driven release

When('the release run is started for tag `v1.4.0`', SLOW, async function () {
  const rr = await release(this, { later: true });
  this.result = await rr.run();
});
Then('it checks out and prepares exactly that tag', SLOW, async function () {
  const rr = this.rr;
  assert.equal(this.result.ok, true, this.result.text);
  assert.notEqual(rr.tagged, rr.tip, 'the fixture has a commit after the tag');
  const identity = parseIdentity(readFileSync(join(rr.out, IDENTITY_NAME), 'utf8'));
  assert.equal(identity.tag, 'v1.4.0');
  assert.equal(identity.commit, rr.tagged, 'the build is of the tagged commit, not of a later one');
  assert.deepEqual(rr.stages(), STAGES);
  // a checkout that is not the tag is refused before anything is built
  rr.git('checkout', '-q', 'main');
  rmSync(rr.out, { recursive: true, force: true });
  const other = await rr.run();
  assert.equal(other.ok, false);
  assert.match(other.sentence, /not the one tag v1\.4\.0 points at/);
  assert.deepEqual(rr.stages(), STAGES, 'no stage ran for the refused run');
});

When('the release run is started for tag `release-1.4`', SLOW, async function () {
  const rr = await release(this);
  this.result = await rr.run({ tag: 'release-1.4' });
});
Then('it refuses the tag and builds nothing', function () {
  const rr = this.rr;
  assert.equal(this.result.ok, false);
  assert.match(this.result.sentence, /is not v<major>\.<minor>\.<patch>/);
  assert.deepEqual(rr.stages(), []);
  assert.deepEqual(rr.ran(), []);
  assert.equal(existsSync(rr.out), false);
  assert.equal(existsSync(rr.buildDir), false);
});

When('a release tag points to a commit that is not on the default branch', SLOW, async function () {
  const rr = await release(this, { tagIt: false });
  rr.git('checkout', '-q', '-b', 'side');
  writeFileSync(join(rr.root, 'side.txt'), 'only on the side branch\n');
  rr.git('add', '-A');
  rr.git('commit', '-q', '-m', 'feat: only on the side branch');
  rr.git('tag', 'v1.4.0');
  this.result = await rr.run();
});
Then('the release run fails before building', function () {
  const rr = this.rr;
  assert.equal(this.result.ok, false);
  assert.match(this.result.sentence, /tag v1\.4\.0 is not on the default branch main/);
  assert.deepEqual(rr.stages(), []);
  assert.deepEqual(rr.ran(), [], 'not even a gate ran');
  assert.equal(existsSync(rr.out), false);
});

// ----------------------------------------------------------------------------------------------- Version consistency

When('the release run is started for tag `v1.4.0` and `pubspec.yaml` says 1.4.0', SLOW, async function () {
  const rr = await release(this);
  this.result = await rr.run({ upTo: 'build' });
});
Then('the version check passes', function () {
  const rr = this.rr;
  assert.equal(this.result.ok, true, this.result.text);
  assert.match(this.result.text, /pubspec\.yaml and CHANGELOG\.md agree with the tag/);
  const alone = node(join(toolsDir, 'release', 'check-version.mjs'), ['v1.4.0', '--root', rr.root, '--default-branch', 'main']);
  assert.equal(alone.code, 0, alone.out);
  assert.match(alone.out, /version check ok: 1\.4\.0 /);
});

When('the tag says 1.4.0 and `pubspec.yaml` says 1.3.9', SLOW, async function () {
  const rr = await release(this, { version: '1.3.9', tag: 'v1.4.0' });
  this.result = await rr.run();
});
Then('the release run fails with a message naming both values and builds nothing', function () {
  const rr = this.rr;
  assert.equal(this.result.ok, false);
  assert.equal(this.result.step, 'verify');
  assert.match(this.result.sentence, /tag v1\.4\.0 says 1\.4\.0 but pubspec\.yaml says 1\.3\.9/);
  assert.deepEqual(rr.stages(), []);
  assert.deepEqual(rr.ran(), []);
  assert.equal(existsSync(rr.out), false);
});

// ----------------------------------------------------------------------------------------------- Gates

When('every gate passes', SLOW, async function () {
  const rr = await release(this);
  this.result = await rr.run({ upTo: 'build' });
});
Then('the release run proceeds to build artefacts', function () {
  const rr = this.rr;
  assert.equal(this.result.ok, true, this.result.text);
  assert.deepEqual(rr.ran(), ALL_GATES, 'the four slow gates ran, in this order');
  assert.deepEqual(rr.stages(), STAGES, 'then the build stages ran');
  assert.ok(this.result.text.indexOf('make audit passes') < this.result.text.indexOf('step 3/3 build'), 'the gates come before the build');
});

When('one BDD scenario fails on the tagged commit', SLOW, async function () {
  const rr = await release(this, { failing: { check: 'Scenario: Resume after a call (features/playback/resume.feature:12) failed' } });
  this.result = await rr.run();
});
Then('no artefact is published and the failing scenario is named in the summary', function () {
  const rr = this.rr;
  assert.equal(this.result.ok, false);
  assert.equal(this.result.step, 'verify');
  assert.match(this.result.sentence, /Scenario: Resume after a call/);
  assert.match(this.result.text, /Scenario: Resume after a call/);
  assert.deepEqual(rr.ran(), ['check'], 'no gate after the failing one ran');
  assert.deepEqual(rr.stages(), []);
  assert.equal(existsSync(rr.out), false, 'no artefact was made');
  assert.ok(!rr.requests.some((r) => !r.startsWith('GET ')), 'no request that could publish');
});

When('a scenario of a released capability is marked work in progress', SLOW, async function () {
  const rr = await release(this, { wipInReleased: true });
  this.result = await rr.run();
});
Then('the release run fails', function () {
  const rr = this.rr;
  assert.equal(this.result.ok, false);
  assert.match(this.result.sentence, /scenario "Adding a book" of the released capability library is still deferred \(@wip LIB-999/);
  assert.deepEqual(rr.ran(), [], 'it fails before the slow gates');
  assert.deepEqual(rr.stages(), []);
});

// ----------------------------------------------------------------------------------------------- Store and open artefacts

When('the build steps finish', SLOW, async function () {
  const rr = await release(this);
  this.result = await rr.run({ upTo: 'build' });
});
Then('the release run holds store and open artefacts for both platforms', function () {
  const rr = this.rr;
  assert.equal(this.result.ok, true, this.result.text);
  const files = expectedFiles('1.4.0');
  assert.deepEqual(Object.keys(files).sort(), ['android-open', 'android-store', 'ios-open', 'ios-store']);
  for (const [group, list] of Object.entries(files)) for (const f of list) assert.ok(existsSync(join(rr.out, group, f)), `${group}/${f}`);
  assert.ok(existsSync(join(rr.out, 'android-store', 'golpo-store-1.4.0.aab')));
  assert.ok(existsSync(join(rr.out, 'ios-store', 'golpo-store-1.4.0.xcarchive')));
  assert.ok(existsSync(join(rr.out, 'ios-open', ipaName('1.4.0'))));
  assert.equal(readdirSync(join(rr.out, 'android-open')).filter((f) => f.endsWith('.apk')).length, apkNames('1.4.0').length);
});

When('the iOS build fails', SLOW, async function () {
  const rr = await release(this);
  this.result = await rr.run({ failStage: 'ios-store' });
});
Then('nothing is published, including the Android assets', function () {
  const rr = this.rr;
  assert.equal(this.result.ok, false);
  assert.match(this.result.sentence, /the stage ios-store .* failed/);
  assert.deepEqual(rr.stages(), ['packages', 'android-store', 'android-open', 'ios-store'], 'the Android builds had run');
  assert.equal(existsSync(rr.out), false, 'no build result is left, so the Android files are gone too');
  assert.equal(existsSync(rr.buildDir), false);
  assert.match(this.result.text, /No build result of this run is left\./);
  assert.ok(!this.result.text.includes('PLAN for'), 'the plan step did not run');
  assert.ok(!rr.requests.some((r) => !r.startsWith('GET ')));
});

// ----------------------------------------------------------------------------------------------- Pinned toolchain

When('a release build starts with a tool whose version differs from the repository\'s pin files', SLOW, async function () {
  const rr = await release(this);
  this.result = await rr.run({ upTo: 'build', tools: { flutter: '3.49.0', dart: '3.14.2', node: '24.8.0', jdk: '17.0.5', androidBuildTools: '36.0.0', xcode: '27.3' } });
});
Then('the build stops and names the tool, its version and the pinned version', function () {
  const rr = this.rr;
  assert.equal(this.result.ok, false);
  assert.equal(this.result.step, 'build');
  assert.match(this.result.sentence, /an installed tool differs from its pin/);
  for (const part of ['flutter', '3.49.0', '3.50.2']) assert.ok(this.result.sentence.includes(part), `${part} in: ${this.result.sentence}`);
  assert.deepEqual(rr.stages(), [], 'no build command was started');
  assert.equal(existsSync(rr.out), false);
});

When('a release step invokes `docker`', SLOW, async function () {
  const rr = await release(this, { dockerUse: true });
  this.result = await rr.run();
  this.guard = spawnSync('sh', [join(toolsDir, 'guardrails', 'no-docker.sh')], { cwd: rr.root, encoding: 'utf8' });
});
Then('the docker guard test fails', function () {
  const rr = this.rr;
  assert.equal(this.guard.status, 1, this.guard.stdout + this.guard.stderr);
  assert.ok((this.guard.stdout + this.guard.stderr).includes('tools/release/build-step.sh'), 'the guard names the file');
  assert.equal(this.result.ok, false, 'release-prepare stops on it');
  assert.match(this.result.sentence, /the docker guard failed \(exit 1\)/);
  assert.deepEqual(rr.stages(), []);
  assert.deepEqual(rr.ran(), [], 'it stops before the slow gates');
});

// ----------------------------------------------------------------------------------------------- Checksums

When('the file is read', SLOW, function () {
  signing(this);
  this.sums = readFileSync(join(this.fx.release, 'SHA256SUMS'), 'utf8');
});
Then('every public asset appears once with its hash', function () {
  const lines = this.sums.split('\n').filter(Boolean);
  const listed = lines.map((l) => /^([0-9a-f]{64}) {2}(\S+)$/.exec(l));
  assert.ok(listed.every(Boolean), this.sums);
  const names = listed.map((m) => m[2]);
  assert.deepEqual([...names].sort(), publicFiles(this.fx.release), 'every public file once and nothing else');
  assert.equal(new Set(names).size, names.length);
  for (const m of listed) assert.equal(m[1], sha(join(this.fx.release, m[2])), m[2]);
  for (const n of apkNames(SIGN_VERSION)) assert.ok(names.includes(n), n);
  assert.ok(names.includes(ipaName(SIGN_VERSION)));
});

// ----------------------------------------------------------------------------------------------- Signed provenance

When('the provenance file is read', SLOW, function () {
  signing(this);
  this.provenance = JSON.parse(readFileSync(join(this.fx.release, 'provenance.json'), 'utf8'));
});
Then('it names the tagged commit, the run and each asset hash', function () {
  const fx = this.fx;
  const commit = spawnSync('git', ['-C', fx.root, 'rev-parse', `${SIGN_TAG}^{commit}`], { encoding: 'utf8' }).stdout.trim();
  assert.equal(this.provenance.tag, SIGN_TAG);
  assert.equal(this.provenance.commit, commit);
  assert.equal(this.provenance.run, RUN);
  assert.ok(this.provenance.builder.toolchain.flutter && Object.keys(this.provenance.builder.pinFiles).length > 0, 'the builder identity');
  const assets = [...apkNames(SIGN_VERSION), ipaName(SIGN_VERSION), 'golpo-release.pub'];
  assert.deepEqual(Object.keys(this.provenance.assets).sort(), [...assets].sort());
  for (const n of assets) assert.equal(this.provenance.assets[n], sha(join(fx.release, n)), n);
});

When('a user verifies the signature with the published public key', SLOW, function () {
  const fx = signing(this);
  this.signed = fx.sign();
  assert.equal(this.signed.code, 0, this.signed.out);
  this.verified = fx.verify();
});
Then('verification succeeds', function () {
  assert.equal(this.verified.code, 0, this.verified.out);
  assert.match(this.verified.out, new RegExp(`${SIGN_TAG} is genuine: both signatures are by`));
  // what a stranger types (ssh-keygen of this machine), when it can check this format
  const stranger = spawnSync('sh', ['-c', verifyCommand(SIGN_TAG, 'SHA256SUMS')], { cwd: this.fx.release, encoding: 'utf8' });
  if (!/unknown option|not found/.test(stranger.stderr)) assert.match(stranger.stdout, /Good "golpo-open\/v0\.0\.1-rc\.1\/SHA256SUMS" signature/, stranger.stderr);
});

When('`SHA256SUMS` is edited after signing', SLOW, function () {
  const fx = signing(this);
  assert.equal(fx.sign().code, 0);
  assert.equal(fx.verify().code, 0, 'it verifies before the edit');
  const file = join(fx.release, 'SHA256SUMS');
  writeFileSync(file, readFileSync(file, 'utf8').replace(/^[0-9a-f]/, (c) => (c === 'a' ? 'b' : 'a')));
  this.verified = fx.verify();
});
Then('signature verification fails', function () {
  assert.notEqual(this.verified.code, 0, this.verified.out);
  assert.match(this.verified.out, /SHA256SUMS/);
});

// ----------------------------------------------------------------------------------------------- Attestation seam

When('a release runs', SLOW, function () {
  const fx = signing(this);
  assert.equal(fx.sign().code, 0);
  assert.equal(fx.verify().code, 0);
  const notes = spawnSync(process.execPath, [join(fx.root, 'tools/release/assets.mjs'), 'notes', '--version', SIGN_VERSION, '--root', fx.root], { encoding: 'utf8', env: fx.env });
  assert.equal(notes.status, 0, notes.stderr);
  this.notes = notes.stdout;
});
Then('every asset is listed in `SHA256SUMS`, the checksums and provenance are signed with the release key, no hosted attestation is published, and the release notes state how to verify the signatures', async function () {
  const dir = this.fx.release;
  const listed = readFileSync(join(dir, 'SHA256SUMS'), 'utf8').split('\n').filter(Boolean).map((l) => l.split('  ')[1]).sort();
  assert.deepEqual(listed, publicFiles(dir), 'every asset is in SHA256SUMS');
  for (const f of ['SHA256SUMS', 'provenance.json']) assert.ok(existsSync(join(dir, `${f}.sig`)), `${f}.sig`);
  assert.deepEqual(await attest(readdirSync(dir)), [], 'the hook makes no record');
  assert.deepEqual(readdirSync(dir).filter((n) => /attest|sigstore|slsa|intoto|\.bundle$/i.test(n)), [], 'no attestation among the assets');
  for (const f of ['SHA256SUMS', 'provenance.json']) assert.ok(this.notes.includes(verifyCommand(SIGN_TAG, f).replace(SIGN_TAG, SIGN_TAG)) || this.notes.includes(`-n golpo-open/${SIGN_TAG}/SHA256SUMS`), `the notes name the check of ${f}`);
  assert.ok(this.notes.includes('ssh-keygen -Y verify -f golpo-release.pub'));
  assert.ok(!/attestation/i.test(this.notes), 'the notes promise no hosted attestation');
});

const stubApi = () => {
  const calls = [];
  return { calls, publishDraft: async (assets, records) => { calls.push({ assets, records }); return 'published'; } };
};
const folderAssets = (dir) => readdirSync(dir).sort().map((name) => ({ name, sha256: sha(join(dir, name)) }));

When('the attestation hook returns no records', SLOW, async function () {
  const fx = signing(this);
  assert.equal(fx.sign().code, 0);
  this.before = { assets: folderAssets(fx.release), sums: readFileSync(join(fx.release, 'SHA256SUMS'), 'utf8') };
  this.api = stubApi();
  this.outcome = await attestBeforePublish({ assets: this.before.assets, api: this.api });
});
Then('the release publishes unchanged, with the same asset list and checksums as before the call', function () {
  assert.equal(this.api.calls.length, 1);
  assert.deepEqual(this.outcome.records, []);
  assert.deepEqual(this.api.calls[0].assets, this.before.assets, 'the asset list handed on is the one before the call');
  assert.deepEqual(folderAssets(this.fx.release), this.before.assets, 'no file changed');
  assert.equal(readFileSync(join(this.fx.release, 'SHA256SUMS'), 'utf8'), this.before.sums);
});

When('the attestation hook throws for an asset', SLOW, async function () {
  const fx = signing(this);
  assert.equal(fx.sign().code, 0);
  this.api = stubApi();
  this.victim = `golpo-open-${SIGN_VERSION}-universal.apk`;
  const hook = async () => { throw Object.assign(new Error('the provider refused'), { asset: this.victim }); };
  this.failure = await attestBeforePublish({ assets: folderAssets(fx.release), api: this.api, hook }).then(() => null, (e) => e);
});
Then('nothing is published and the failure names the asset', function () {
  assert.ok(this.failure instanceof AttestationError, String(this.failure));
  assert.equal(this.api.calls.length, 0, 'publishing was never reached');
  assert.equal(this.failure.asset, this.victim);
  assert.ok(this.failure.message.includes(this.victim) && this.failure.message.includes('nothing was published'), this.failure.message);
});

// ----------------------------------------------------------------------------------------------- Manual publish step

When('the builds and checks succeed', SLOW, async function () {
  const rr = await release(this);
  this.releases = join(rr.base, 'golpo-releases');
  mkdirSync(join(this.releases, 'altstore'), { recursive: true });
  cpSync(join(toolsDir, 'release', 'altstore', 'base.json'), join(this.releases, 'altstore', 'source.json'));
  writeFileSync(join(this.releases, 'README.md'), 'releases\n');
  this.releasesBefore = snapshot(this.releases);
  this.tagsBefore = rr.git('tag', '--list');
  this.result = await rr.run();
});
Then('the release run ends with a plan summary and publishes nothing', function () {
  const rr = this.rr;
  assert.equal(this.result.ok, true, this.result.text);
  assert.match(this.result.text, /PLAN for v1\.4\.0/);
  assert.match(this.result.text, /release-prepare published, signed, uploaded and tagged nothing, and changed no repository\./);
  assert.ok(this.result.text.trimEnd().endsWith('release-prepare: every step passed.'), 'the plan is the last thing it does');
  assert.ok(!existsSync(join(rr.out, 'SHA256SUMS')) && !existsSync(join(rr.out, 'provenance.json')), 'nothing signed or summed');
  assert.equal(rr.git('tag', '--list'), this.tagsBefore);
  assert.deepEqual(snapshot(this.releases), this.releasesBefore);
  assert.ok(!rr.requests.some((r) => !r.startsWith('GET ')), `requests: ${rr.requests.join(', ')}`);
});

When('the owner never starts the publish run', SLOW, async function () {
  const rr = await release(this);
  this.releases = join(rr.base, 'golpo-releases');
  mkdirSync(this.releases, { recursive: true });
  writeFileSync(join(this.releases, 'README.md'), 'releases\n');
  this.releasesBefore = snapshot(this.releases);
  this.result = await rr.run();
});
Then('nothing is published', function () {
  const rr = this.rr;
  assert.equal(this.result.ok, true, this.result.text);
  assert.deepEqual(snapshot(this.releases), this.releasesBefore, 'the releases repository is as it was');
  assert.deepEqual(rr.requests.filter((r) => !r.startsWith('GET ')), [], 'no request that creates or changes a release');
  const result = readdirSync(rr.out, { recursive: true }).map(String);
  assert.deepEqual(result.filter((n) => /SHA256SUMS|\.sig$|provenance\.json|golpo-release\.pub/.test(n)), [], 'nothing was summed or signed');
});

When('the release run finishes', SLOW, async function () {
  const rr = await release(this);
  this.result = await rr.run();
});
Then('the summary lists version, asset names, hashes of the unsigned build outputs and the approved release notes, and says the final checksums are computed after signing', function () {
  const rr = this.rr;
  const t = this.result.text;
  assert.equal(this.result.ok, true, t);
  assert.match(t, /version        1\.4\.0 \(version code 1040099\)/);
  for (const n of [...apkNames('1.4.0'), ipaName('1.4.0'), 'SHA256SUMS', 'provenance.json']) assert.ok(t.includes(n), n);
  assert.ok(t.includes('  | - You can now jump between chapters.') && t.includes('  | - Fixed a crash on start.'), 'the approved notes');
  let hashed = 0;
  for (const group of readdirSync(rr.out, { withFileTypes: true }).filter((d) => d.isDirectory())) {
    for (const f of readdirSync(join(rr.out, group.name), { withFileTypes: true }).filter((d) => d.isFile())) {
      assert.ok(t.includes(sha(join(rr.out, group.name, f.name))), `the hash of ${group.name}/${f.name}`);
      hashed += 1;
    }
  }
  assert.ok(hashed >= 8, `hashed ${hashed} files`);
  assert.match(t, /final SHA256SUMS is computed by `make release-publish` AFTER signing/);
});

// ----------------------------------------------------------------------------------------------- Secrets

When('a build step runs in the release run', SLOW, function () {
  const base = mkdtempSync(join(tmpdir(), 'golpo-secrets-'));
  (this.rpCleanups ??= []).push(() => rmSync(base, { recursive: true, force: true }));
  const policy = join(toolsDir, 'release', 'secrets-policy.mjs');
  this.thisRepo = node(policy, [realRoot]);
  // a build script and a workflow that read a signing key: what the policy must stop
  mkdirSync(join(base, '.github', 'workflows'), { recursive: true });
  mkdirSync(join(base, 'tools', 'release'), { recursive: true });
  writeFileSync(join(base, '.github', 'workflows', 'build.yml'), 'name: build\non:\n  push:\n    branches: [main]\njobs:\n  a:\n    runs-on: ubuntu-24.04\n    steps:\n      - name: build\n        env:\n          K: ${{ secrets.SOME_KEY }}\n        run: echo\n');
  writeFileSync(join(base, 'tools', 'release', 'build-step.sh'), '#!/bin/sh\ncat "$RELEASE_KEY" > /dev/null\n');
  this.bad = node(policy, [base]);
});
Then('it cannot read the signing key or the token', function () {
  assert.equal(this.thisRepo.code, 0, this.thisRepo.out);
  assert.match(this.thisRepo.out, /secrets-policy: PASS/);
  assert.equal(this.bad.code, 1, this.bad.out);
  assert.match(this.bad.out, /^\.github\/workflows\/build\.yml:\d+ {2}\[workflow\]/m, this.bad.out);
  assert.match(this.bad.out, /^tools\/release\/build-step\.sh:2 {2}\[variable\] RELEASE_KEY/m, this.bad.out);
});

// ----------------------------------------------------------------------------------------------- Dry run, documentation

When('a dry run completes', SLOW, async function () {
  const rr = await release(this, { tagIt: false });
  this.releases = join(rr.base, 'golpo-releases');
  mkdirSync(join(this.releases, 'altstore'), { recursive: true });
  cpSync(join(toolsDir, 'release', 'altstore', 'base.json'), join(this.releases, 'altstore', 'source.json'));
  this.releasesBefore = snapshot(this.releases);
  this.result = await rr.run({ dryRun: true });
});
Then('the releases repository is unchanged and the summary lists the planned assets', function () {
  const rr = this.rr;
  const t = this.result.text;
  assert.equal(this.result.ok, true, t);
  assert.match(t, /\(DRY RUN: nothing is built or published\)/);
  assert.match(t, /PLAN for v1\.4\.0 {2}\(DRY RUN: it can never be published as it is\)/);
  for (const n of [...apkNames('1.4.0'), ipaName('1.4.0'), 'SHA256SUMS', 'provenance.json']) assert.ok(t.includes(n), n);
  assert.deepEqual(snapshot(this.releases), this.releasesBefore);
  assert.equal(rr.git('tag', '--list'), '', 'no tag was made');
  assert.deepEqual(rr.requests.filter((r) => !r.startsWith('GET ')), []);
  assert.ok(!existsSync(join(rr.out, 'SHA256SUMS')));
});

When('the document is read', function () {
  const text = readFileSync(join(realRoot, 'docs', 'releasing.md'), 'utf8');
  const at = text.indexOf('### When a key or the password is lost for good');
  assert.notEqual(at, -1, 'the section of docs/releasing.md exists');
  const rest = text.slice(at + 1);
  const end = rest.search(/\n#{2,3} /);
  this.section = rest.slice(0, end < 0 ? undefined : end);
});
Then('it explains what loss of the signing key means for existing installs and what to do', function () {
  const s = this.section.replace(/\s+/g, ' ');
  assert.match(s, /Installed copies of Golpo Open keep working, but they can never be updated again/);
  assert.match(s, /Android refuses an app with the same id and another key, unless the user uninstalls the old one, which deletes its data/);
  assert.match(s, /new application id/);
  assert.match(s, /What to do: publish nothing; write a notice on the releases page/);
  assert.match(s, /\*\*Only the signing key is lost:\*\* replace it/);
});

// ----------------------------------------------------------------------------------------------- The publish run

When('the publish step runs', SLOW, async function () {
  Object.assign(this, await publishSituation(this));
  this.pub = await this.f.run(this.g);
});
Then('only open-flavour files are attached to the public release', function () {
  assert.equal(this.pub.error, null, this.pub.out);
  const made = this.g.state.releases.find((r) => r.tag_name === 'v1.4.0');
  assert.equal(made.draft, false);
  assert.deepEqual(names(made), [...allowedAssets('1.4.0')].sort());
  assert.deepEqual(names(made).filter((n) => /store|\.aab$|\.xcarchive/i.test(n)), [], 'no store file is attached');
  // the store files were built and are in the build result: they were left out, not missing
  assert.ok(existsSync(join(this.f.result, 'android-store', 'golpo-store-1.4.0.aab')));
  assert.ok(existsSync(join(this.f.result, 'ios-store', 'golpo-store-1.4.0.xcarchive')));
});

When("a downloaded asset's hash differs from the file", SLOW, async function () {
  Object.assign(this, await publishSituation(this));
  this.before = view(this.g);
  this.g.fault(at('GET', '/releases/assets/\\d+'), (state) => { state.releases.at(-1).assets[2].served = Buffer.from('other bytes'); });
  this.pub = await this.f.run(this.g);
});
Then('the publish run fails and the release stays unpublished', function () {
  assert.match(this.pub.error?.message ?? 'no failure', /what GitHub gives back is not what was uploaded/);
  assert.deepEqual(view(this.g), this.before, 'nothing that people see has changed');
  assert.deepEqual(this.g.state.releases.filter((r) => r.draft), [], 'the draft is deleted too');
  assert.deepEqual(this.f.leftovers(), [], 'no signed file is left');
  assert.ok(this.g.requests.some((q) => q.line.startsWith('DELETE ')));
});

When("an account other than the owner's starts the publish run", SLOW, async function () {
  Object.assign(this, await publishSituation(this));
  // key files that do not exist: a run that got as far as the keys would say so
  this.pub = await this.f.run(this.g, { account: async () => 'somebody-else', keystore: '/nowhere/a', signingKey: '/nowhere/b' });
});
Then('the run fails before reading any secret', function () {
  assert.match(this.pub.error?.message ?? 'no failure', /the GitHub account of this Mac is somebody-else\. Only gamesbrainiac may run this/);
  assert.deepEqual(this.pub.asked, [], 'no plan code, no tag, no token and no key was asked for');
  assert.deepEqual(this.g.requests, [], 'the token was never used');
  assert.deepEqual(this.f.leftovers(), []);
});

When('the logs of a release and a publish run are scanned', SLOW, async function () {
  Object.assign(this, await publishSituation(this));
  this.pub = await this.f.run(this.g);
  const rr = await release(this);
  this.prepared = await rr.run();
});
Then('no secret value appears', function () {
  assert.equal(this.pub.error, null, this.pub.out);
  assert.equal(this.prepared.ok, true, this.prepared.text);
  const f = this.f;
  const needles = [['token', Buffer.from(f.token)], ['password', Buffer.from(f.key.password)], ...keyNeedles(f.key), ...f.signingKey.needles];
  const scan = (text) => needles.filter(([, needle]) => Buffer.from(text).includes(needle)).map(([what]) => what);
  assert.deepEqual(scan(this.pub.out), [], 'the log of the publish run');
  assert.deepEqual(scan(this.prepared.text), [], 'the log of the release run');
  assert.deepEqual(leaksIn(f.base, needles), [], 'no file and no argument or environment of the signing commands');
  // the scan is not blind
  assert.deepEqual(scan(`${this.pub.out}\nleaked: ${f.token} and ${f.key.password}`), ['token', 'password']);
  assert.match(this.pub.out, /PASS: v1\.4\.0 is public/);
});

When('every step succeeds', SLOW, async function () {
  Object.assign(this, await publishSituation(this));
  this.pub = await this.f.run(this.g);
});
Then('the release is public with all assets and the source lists the new version', function () {
  assert.equal(this.pub.error, null, this.pub.out);
  const [old, made] = this.g.state.releases;
  assert.equal(old.tag_name, 'v1.3.2');
  assert.deepEqual([made.tag_name, made.draft, made.latest], ['v1.4.0', false, true]);
  assert.deepEqual(names(made), [...allowedAssets('1.4.0')].sort(), 'all assets');
  assert.deepEqual(listedVersions(this.g), ['1.4.0', '1.3.2']);
  assert.deepEqual(validateSource(JSON.parse(this.g.state.files[SOURCE])), []);
  const lines = this.g.requests.map((q) => q.line);
  assert.ok(lines.lastIndexOf(`PATCH ${R}/releases/${made.id}`) < lines.lastIndexOf(`POST ${R}/git/trees`), 'the source comes after the publication');
  assert.equal(lines.at(-1), `PATCH ${R}/git/refs/heads/main`, 'and is the last request');
});

When('one asset upload fails', SLOW, async function () {
  Object.assign(this, await publishSituation(this));
  this.before = view(this.g);
  this.g.fault(at('POST', '/releases/\\d+/assets'), 500);
  this.pub = await this.f.run(this.g);
});
Then('the draft is deleted and neither release nor source changes', function () {
  assert.match(this.pub.error?.message ?? 'no failure', /GitHub answered 500 to POST/);
  assert.deepEqual(this.g.state.releases.filter((r) => r.draft), [], 'the draft is deleted');
  assert.deepEqual(view(this.g), this.before, 'no release and no file changed');
  assert.equal(this.g.state.commits.length, 1, 'no commit was made');
  assert.ok(this.g.requests.some((q) => q.line.startsWith('DELETE ')));
  assert.deepEqual(this.f.leftovers(), []);
});

When('the source commit fails after the release is published', SLOW, async function () {
  Object.assign(this, await publishSituation(this));
  this.before = view(this.g);
  this.g.fault(at('PATCH', '/git/refs/heads/main'), 422);
  this.pub = await this.f.run(this.g);
});
Then('the release is returned to draft and the source is left unchanged', function () {
  assert.match(this.pub.error?.message ?? 'no failure', /GitHub answered 422 to PATCH/);
  assert.deepEqual(this.g.state.releases.filter((r) => r.draft).map((r) => r.tag_name), ['v1.4.0'], 'the release is a draft again');
  assert.deepEqual(view(this.g), this.before, 'what people see is as before: the source and the files too');
  assert.deepEqual(listedVersions(this.g), ['1.3.2']);
  assert.match(this.pub.out, /v1\.4\.0 is a draft again.*\n.*altstore\/source\.json and checksums\/ are unchanged/);
  assert.deepEqual(this.f.leftovers(), []);
});

// ----------------------------------------------------------------------------------------------- Withdrawal

const newestListed = (g) => JSON.parse(g.state.files[SOURCE]).apps[0].versions[0]?.version;

When('the owner withdraws version 1.4.0', SLOW, async function () {
  Object.assign(this, await withdrawalSituation(this));
  this.run1 = await withdraw(this, this.g, { token: this.token });
});
Then("the repository's latest release is 1.3.2 and the source's newest entry is 1.3.2", async function () {
  assert.equal(this.run1.error, null, this.run1.out);
  assert.match(this.run1.out, /PASS: v1\.4\.0 is withdrawn/);
  assert.equal(await this.latest(), 'v1.3.2');
  assert.equal(newestListed(this.g), '1.3.2');
  assert.deepEqual(this.g.state.releases.map((r) => [r.tag_name, r.draft]), [['v1.3.2', false], ['v1.4.0', true]], 'back to draft, not deleted');
  assert.match(this.run1.out, /A phone with an old copy still shows 1\.4\.0/, 'installed copies are not removed, and it says so');
});

When('the owner withdraws the only published release', SLOW, async function () {
  Object.assign(this, await withdrawalSituation(this, ['1.4.0']));
  this.run1 = await withdraw(this, this.g, { token: this.token });
});
Then('the repository has no latest release, the source lists no versions and the app announces nothing', async function () {
  assert.equal(this.run1.error, null, this.run1.out);
  assert.equal(await this.latest(), 404, 'GitHub has no latest release: what the app reads as "no release"');
  assert.equal(latestOf(this.g.state.releases) ?? null, null);
  assert.deepEqual(listedVersions(this.g), []);
  assert.match(this.run1.out, /The latest release is none/);
});

When('withdrawal runs twice', SLOW, async function () {
  Object.assign(this, await withdrawalSituation(this));
  this.run1 = await withdraw(this, this.g, { token: this.token });
  assert.equal(this.run1.error, null, this.run1.out);
  this.afterFirst = JSON.stringify([this.g.state.files, this.g.state.commits, this.g.state.releases]);
  this.requestsAfterFirst = this.g.requests.length;
  this.run2 = await withdraw(this, this.g, { token: this.token });
});
Then('the second run changes nothing and reports success', function () {
  assert.equal(this.run2.error, null, this.run2.out);
  assert.match(this.run2.out, /PASS: .* is withdrawn/);
  assert.match(this.run2.out, /is withdrawn already, and nothing had to be changed/);
  assert.equal(JSON.stringify([this.g.state.files, this.g.state.commits, this.g.state.releases]), this.afterFirst);
  assert.ok(this.g.requests.slice(this.requestsAfterFirst).every((q) => /^(?:GET|HEAD) /.test(q.line)), 'it only looked');
});

When('the app checks after withdrawal', SLOW, async function () {
  Object.assign(this, await withdrawalSituation(this));
  const apk = (tag) => `${this.g.url}/web/gamesbrainiac/golpo-releases/releases/download/${tag}/golpo-open-${tag.slice(1)}-arm64-v8a.apk`;
  assert.equal((await fetch(apk('v1.4.0'))).status, 200, 'it could be downloaded before');
  this.run1 = await withdraw(this, this.g, { token: this.token });
  this.apk = apk;
});
Then('it does not announce version 1.4.0', async function () {
  assert.equal(this.run1.error, null, this.run1.out);
  // the update check reads the latest release (updater_compat_test.dart): it is now 1.3.2, which no installed copy needs
  assert.equal(await this.latest(), 'v1.3.2');
  assert.notEqual(await this.latest(), 'v1.4.0');
  assert.equal((await fetch(this.apk('v1.4.0'))).status, 404, 'and no file of 1.4.0 can be downloaded');
  assert.equal((await fetch(this.apk('v1.3.2'))).status, 200);
});

// ----------------------------------------------------------------------------------------------- Deferred: the steps still pending

// The token of the releases repository (task 5.2, OPN-502): it is GitHub that refuses it elsewhere, and only a real
// fine-grained token the owner makes can show it; the fake GitHub here only plays what GitHub does.
stub('OPN-502', 'the token is used on the code repository');
stub('OPN-502', 'the request is refused');
// The documented dry run (task 5.2, OPN-502): the real command stops at the build step on a Mac without the Android
// command-line tools (docs/releasing.md, "The dry run"); the real dry run is made with the first release.
stub('OPN-502', 'the documented dry-run commands are executed');
stub('OPN-502', 'they succeed');
