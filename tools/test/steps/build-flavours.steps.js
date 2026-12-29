import { After, Given, When, Then } from '@cucumber/cucumber';
import { spawnSync } from 'node:child_process';
import { cpSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import assert from 'node:assert/strict';
import { FLAVOURS, checkArtefact } from '../../release/guard/guard.mjs';
import { apkFiles, zip } from '../../release/test/guard-fixture.mjs';
import { checkIcons } from '../../brand/check.mjs';
import { verifyAndroid } from '../../build-check/verify.mjs';
import { createFixture } from '../../build-check/test/fixture.mjs';
import { checkManifest, checkSourceEntitlements, sharedSchemes } from '../../release/guard/isolation.mjs';
import { sourceManifests } from '../support/source-manifest.js';

// Steps of the @build-flavours @tooling scenarios (task OPN-101). The steps that are still stubs fail with
// "pending (OPN-114)": they belong to scenarios that stay deferred (a real build of the open flavour, the commands of
// docs/flavours.md that build, the device runs), the rest are real. Cucumber matches a step by its text whatever its
// keyword, so each text is registered once.

const stub = (text, pattern) => Given(new RegExp(pattern), () => {
  throw new Error(`pending (OPN-114): ${text}`);
});

stub("a clean checkout", "^a clean checkout$");
stub("a developer runs the build for the \"open\" flavour", "^a developer runs the build for the \"([^\"]*)\" flavour$");
stub("a device that has the store build with a library", "^a device that has the store build with a library$");
stub("both appear with the names \"Golpo\" and \"Golpo Open\"", "^both appear with the names \"([^\"]*)\" and \"([^\"]*)\"$");
stub("both apps are on the home screen", "^both apps are on the home screen$");
stub("each command succeeds", "^each command succeeds$");
stub("each produces the artefact the document names", "^each produces the artefact the document names$");
stub("neither replaced the other", "^neither replaced the other$");
stub("the app is produced as the open edition with the open identity", "^the app is produced as the open edition with the open identity$");
stub("the commands of docs/flavours.md are executed", "^the commands of docs\\/flavours\\.md are executed$");
stub("the open build starts with an empty library and empty settings", "^the open build starts with an empty library and empty settings$");
stub("the open icon carries a visible shape or text badge that the store icon lacks", "^the open icon carries a visible shape or text badge that the store icon lacks$");
stub("the owner compares the two icons", "^the owner compares the two icons$");
stub("the owner installs and opens the open build", "^the owner installs and opens the open build$");
stub("the owner looks at the home screen", "^the owner looks at the home screen$");
stub("the store build and the open build are installed on one device", "^the store build and the open build are installed on one device$");

// Every step below that needs a repository fixture or a copy of files keeps it in this world and the hook removes it.
After(function () {
  for (const f of this.fixtures ?? []) f.cleanup();
  for (const d of this.tempDirs ?? []) rmSync(d, { recursive: true, force: true });
});

// Real steps (task OPN-103, add-open-distribution 1.3): the flavoured make targets refuse a build with
// no flavour or an unknown one before anything is built (tools/lib/flavour.sh, exit 2), so these run
// the real targets in every gate; GOLPO_SKIP_BUILD=1 is a second guard against a real build.
const repo = join(dirname(fileURLToPath(import.meta.url)), '../../..');
const make = (target) => {
  const r = spawnSync('make', ['--no-print-directory', target], {
    cwd: repo, encoding: 'utf8', timeout: 60_000, env: { ...process.env, GOLPO_SKIP_BUILD: '1', GOLPO_CONTAINER_NO_BUILD: '1' },
  });
  return { target, code: r.status ?? -1, out: (r.stdout ?? '') + (r.stderr ?? '') + (r.error ? String(r.error) : '') };
};
// Every unflavoured build entry point of the Makefile.
const unflavoured = ['build-android', 'build-ios', 'install-android', 'run-android', 'container-build-android'];

When('a build is started without naming a flavour', function () {
  this.builds = unflavoured.map(make);
});

When(/^a build names the flavour "([^"]*)"$/, function (flavour) {
  this.builds = ['build-android', 'build-ios', 'install-android', 'run-android', 'container-build-android']
    .map((t) => make(`${t}-${flavour}`));
  for (const b of this.builds) assert.match(b.out, new RegExp(`unknown build flavour "${flavour}"`), `${b.target}: ${b.out}`);
});

Then(/^the build fails with a message listing the flavours "([^"]*)" and "([^"]*)"$/, function (a, b) {
  for (const r of this.builds) {
    assert.equal(r.code, 2, `make ${r.target} exited ${r.code}, wanted 2: ${r.out}`);
    assert.ok(r.out.includes(`valid flavours: ${a}, ${b}`), `make ${r.target} does not list the flavours: ${r.out}`);
    assert.doesNotMatch(r.out, /^building:/m, `make ${r.target} started a build: ${r.out}`);
  }
});

// Real steps (task OSP-402, open-store-plugins 4.2): the defines are checked while the app compiles, so the step compiles
// app/lib/flavour/flavour.dart (through its probe) with the defines of the build. app/test/flavour/flavour_test.dart does
// it for every combination.
When(/^a build sets the "([^"]*)" flavour together with a releases repository$/, { timeout: 120_000 }, function (flavour) {
  const dir = mkdtempSync(join(tmpdir(), 'golpo-flavour-'));
  try {
    const r = spawnSync('bash', ['-c',
      'source tools/lib/toolchain.sh && cd app && dart_cmd compile kernel "-DGOLPO_FLAVOUR=$1" -DGOLPO_RELEASES_REPO=owner/name '
      + '-o "$2/probe.dill" test/flavour/flavour_probe.dart', 'bash', flavour, dir],
    { cwd: repo, encoding: 'utf8', timeout: 110_000, env: { ...process.env, REPO_ROOT: repo } });
    this.compiled = { code: r.status, out: (r.stdout ?? '') + (r.stderr ?? '') };
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

Then('the build fails with an error naming the inconsistency', function () {
  assert.notEqual(this.compiled.code, 0, `the build compiled: ${this.compiled.out}`);
  assert.match(this.compiled.out, /GOLPO_FLAVOUR \/ GOLPO_RELEASES_REPO disagree/);
});

// Real steps (task OPN-116, add-open-distribution 1.16): app/test/flavour/no_releases_requests_test.dart
// runs the widget journeys under the store defines with every outbound request recorded, and writes them
// to app/build/outbound-requests-store.json. `make test` has just run it (tools/test.sh); a file that is
// older than the test or its recorder is stale, so the step runs the test itself then.
const recordFile = join(repo, 'app/build/outbound-requests-store.json');
const recordSources = ['app/test/flavour/no_releases_requests_test.dart', 'app/test/support/outbound_requests.dart']
  .map((f) => join(repo, f));

Given('the store build runs its full journey tests', { timeout: 20 * 60_000 }, function () {
  const fresh = existsSync(recordFile)
    && recordSources.every((f) => statSync(recordFile).mtimeMs > statSync(f).mtimeMs);
  if (fresh) return;
  const r = spawnSync('bash', ['-c',
    'source tools/lib/toolchain.sh && cd app && flutter_cmd test --dart-define=GOLPO_FLAVOUR=store '
    + 'test/flavour/no_releases_requests_test.dart'],
  { cwd: repo, encoding: 'utf8', timeout: 19 * 60_000, env: { ...process.env, REPO_ROOT: repo } });
  assert.equal(r.status, 0, `the store journeys failed (${r.status}): ${(r.stdout ?? '').slice(-2000)}${r.stderr ?? ''}`);
});

When('the recorded outbound requests are read', function () {
  assert.ok(existsSync(recordFile), `${recordFile} was not written`);
  this.recorded = JSON.parse(readFileSync(recordFile, 'utf8'));
});

// Independent of the Dart matcher: the repository from tools/versions.env, host and path
// case-insensitive, redirects were recorded as requests of their own.
Then('no request went to the releases repository', function () {
  const repoName = /^RELEASES_REPO=(.+)$/m.exec(readFileSync(join(repo, 'tools/versions.env'), 'utf8'))[1].trim().toLowerCase();
  const [owner, name] = repoName.split('/');
  const assetHosts = ['objects.githubusercontent.com', 'release-assets.githubusercontent.com', 'github-releases.githubusercontent.com'];
  const bad = this.recorded.filter(({ url }) => {
    const u = new URL(url.includes('://') ? url : `x://${url.replace(/^\/\//, '')}`);
    const host = u.hostname.toLowerCase().replace(/\.+$/, '');
    const path = u.pathname.toLowerCase();
    return assetHosts.includes(host) || host === `${owner}.github.io`
      || path.includes(`/${owner}/${name}`) || path.includes(`/repos/${owner}/${name}`);
  });
  assert.deepEqual(bad, [], `requests to the releases repository: ${JSON.stringify(bad)}`);
});

// Real steps (task OPN-111, add-open-distribution 1.11): the artefact guard on stand-in APKs made here. The real builds
// are checked by `make guard-flavours`. OPN-114 removes the @wip tags of these scenarios.
const LEAKED = 'UpdateBanner';
const artefact = (flavour, options) => function () {
  this.artefact = { flavour, bytes: zip(apkFiles(flavour, options)) };
};
const scan = ({ flavour, bytes }) => {
  const dir = mkdtempSync(join(tmpdir(), 'golpo-guard-'));
  try {
    const path = join(dir, 'app.apk');
    writeFileSync(path, bytes);
    // The markers alone: a stand-in file has no compiled manifest for the isolation check, which has its own tests.
    return checkArtefact(path, flavour, { isolation: false });
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
};
const guard = function () {
  this.guard = scan(this.artefact);
};
Given('a clean store artefact', artefact('store'));
Given('a store artefact', artefact('store'));
Given('a complete open artefact', artefact('open'));
Given('a store artefact in which open-only code is reachable', artefact('store', { texts: () => [LEAKED] }));
When('the guard test scans it', guard);
When('it is scanned for the releases repository address and the AltStore source address', guard);

Then('it finds none of the open-only symbols', function () {
  assert.equal(this.guard.snapshots.length, 3);
  for (const s of this.guard.snapshots) assert.deepEqual([...s.found.keys()], []);
});
Then('it finds all the open-only symbols', function () {
  assert.equal(this.guard.snapshots.length, 3);
  assert.deepEqual(this.guard.findings.filter((f) => f.type === 'missing'), []);
  for (const s of this.guard.snapshots) assert.ok(s.found.has('update-checker-code') && s.found.has('releases-repository'), s.abi);
});
Then('the guard test passes', function () {
  assert.deepEqual(this.guard.findings, []);
});
Then('the guard test fails', function () {
  assert.notEqual(this.guard.findings.length, 0);
});
Then('it names the leaked symbol', function () {
  assert.ok(this.guard.findings.every((f) => f.type === 'leak' && f.marker.text === LEAKED), JSON.stringify(this.guard.findings));
});

// open-store-plugins task 3.4: the routes without the warning are refused in both editions. The routes stay in the stand-in
// files, so the warning is the only thing missing.
const WARNING = 'Unverified plugin \u2014 Golpo cannot confirm who made this';
Given('an artefact of each flavour with the plugin install routes but without the unverified warning', function () {
  this.artefacts = FLAVOURS.map((flavour) => ({ flavour, bytes: zip(apkFiles(flavour, { without: () => [WARNING] })) }));
});
When('the guard test scans both artefacts', function () {
  this.guards = this.artefacts.map((a) => ({ flavour: a.flavour, ...scan(a) }));
});
Then('the guard test fails for each of them', function () {
  assert.deepEqual(this.guards.map((g) => g.flavour), ['store', 'open']);
  for (const g of this.guards) {
    assert.equal(g.findings.length, g.snapshots.length, `${g.flavour}: ${JSON.stringify(g.findings)}`);
    for (const s of g.snapshots) assert.ok(s.both.has('link-install-code') && s.both.has('file-install-code'), `${g.flavour} ${s.abi}`);
  }
});
Then('it names the missing warning text', function () {
  for (const g of this.guards) for (const f of g.findings) assert.deepEqual([f.type, f.marker.text], ['missing', WARNING]);
});
Then('neither address is present', function () {
  assert.deepEqual(this.guard.findings.filter((f) => ['releases-repository', 'altstore-source'].includes(f.marker?.id)), []);
});

// Real steps (task OPN-114, add-open-distribution 1.14).
//
// Both flavours before a push, break only in open, and the identifier check: the real `make build-check` logic
// (tools/build-check/run.mjs) runs on a fixture repository with the stand-in build command of its own tests
// (tools/build-check/test/fake-make.mjs), which writes pretend APKs and breaks the target the scenario names. Nothing is
// built: no Flutter, Gradle or Xcode runs, and `make guard-flavours`, `make flavour-parity` and `make check` are pretend
// targets there too. iOS is left out (SKIP_IOS) so that the steps run the same on every machine; the scenarios are
// about the Android builds. tools/versions.env is the repository's own, so the ids are the real ones.
const fixtureOf = (world) => {
  const f = createFixture();
  (world.fixtures ??= []).push(f);
  f.write('tools/versions.env', readFileSync(join(repo, 'tools/versions.env'), 'utf8'));
  f.write('app/lib/main.dart', 'void main() { print("a change to be pushed"); }\n');
  f.commit();
  return f;
};
const checkLine = (out, label) => out.split('\n').find((l) => /^(PASS|FAIL|SKIP|NOT CHECKED)\s/.test(l) && l.includes(label));

Given('a change to be pushed', function () {
  this.fixture = fixtureOf(this);
  this.fake = {};
});
Given('a change that breaks only the open flavour', function () {
  this.fixture = fixtureOf(this);
  this.fake = { 'build-android-open': { status: 1 } };
});
When(/^the build check runs(?: on it)?$/, { timeout: 120_000 }, function () {
  this.run = this.fixture.run({ SKIP_IOS: '1' }, this.fake);
});
Then(/^it reports a separate result for the (store|open) Android build and test run$/, function (flavour) {
  const line = checkLine(this.run.out, `android ${flavour}`);
  assert.ok(line, `no result line for android ${flavour}:\n${this.run.out}`);
  assert.match(line, /^PASS\s/, line);
  assert.deepEqual(this.fixture.calls().filter((c) => c === `build-android-${flavour}`), [`build-android-${flavour}`]);
  const other = flavour === 'store' ? 'open' : 'store';
  assert.notEqual(line, checkLine(this.run.out, `android ${other}`), 'the two flavours share one result line');
});
Then('the build check fails', function () {
  assert.notEqual(this.run.code, 0, this.run.out);
});
Then('it names the open flavour', function () {
  assert.match(checkLine(this.run.out, 'android open') ?? '', /^FAIL\s+android open\s/, this.run.out);
  assert.match(this.run.out, /build-check: FAIL: android-open/);
  // Only the open flavour broke, so the store one is reported on its own line and is not blamed.
  assert.match(checkLine(this.run.out, 'android store') ?? '', /^PASS\s/, this.run.out);
  assert.doesNotMatch(this.run.out, /build-check: FAIL:[^\n]*android-store/);
});

Given('a built open package and a built store package', function () {
  this.fixture = fixtureOf(this);
  const r = this.fixture.run({ SKIP_IOS: '1' });
  assert.equal(r.code, 0, r.out);
  this.apks = { store: 'app-store-debug.apk', open: 'app-open-debug.apk' };
});
When('the build check inspects the application or bundle id of each', function () {
  const sdk = join(dirname(this.fixture.root), 'sdk');
  this.ids = {};
  for (const [flavour, name] of Object.entries(this.apks)) {
    const apk = join(this.fixture.root, 'app/build/app/outputs/flutter-apk', name);
    const result = verifyAndroid({ apk, flavour, root: this.fixture.root, env: { ANDROID_HOME: sdk } });
    assert.deepEqual(result.problems.filter((p) => /application id/.test(p)), [], `${flavour}: ${result.problems}`);
    this.ids[flavour] = /(?:^|\s)id (\S+), label/.exec(result.notes.join('\n'))?.[1];
  }
});
Then(/^the open id ends in "([^"]*)"$/, function (suffix) {
  assert.ok(this.ids.open?.endsWith(suffix), `open id: ${this.ids.open}`);
});
Then('the store id does not', function () {
  assert.ok(this.ids.store, 'the build check did not read the store id');
  assert.ok(!this.ids.store.endsWith('.open'), `store id: ${this.ids.store}`);
  assert.notEqual(this.ids.store, this.ids.open);
});

// The icon check on a copy of the real icon files with one density of the open set removed.
Given(/^the open icon set lacks the density "([^"]*)"$/, function (density) {
  const root = mkdtempSync(join(tmpdir(), 'golpo-icons-'));
  (this.tempDirs ??= []).push(root);
  for (const rel of ['app/android/app/src/main/res', 'app/android/app/src/open/res', 'app/ios/Runner/Assets.xcassets', 'app/ios/Runner.xcodeproj/project.pbxproj']) {
    mkdirSync(join(root, rel, '..'), { recursive: true });
    cpSync(join(repo, rel), join(root, rel), { recursive: true });
  }
  assert.deepEqual(checkIcons(root), [], 'the copy of the committed icons is not clean to begin with');
  rmSync(join(root, `app/android/app/src/open/res/mipmap-${density}`), { recursive: true });
  this.iconRoot = root;
});
When('the icon check runs', function () {
  this.problems = checkIcons(this.iconRoot);
});
Then(/^the check fails and names the missing size "([^"]*)"$/, function (density) {
  assert.ok(this.problems.length > 0, 'the icon check passed');
  assert.ok(this.problems.some((p) => p.startsWith(`open: ${density} `) && /is missing/.test(p)), this.problems.join('\n'));
});

// No cross-reads: the isolation check of the artefact guard (tools/release/guard/isolation.mjs) on what the app sources
// give each edition: the Android manifests with the placeholders of that edition filled in, and the iOS entitlements
// files that both editions are built from. The built packages are judged by `make guard-flavours`.
const EDITION_IDS = () => {
  const v = readFileSync(join(repo, 'tools/versions.env'), 'utf8');
  const get = (k) => new RegExp(`^${k}=(.+)$`, 'm').exec(v)[1].trim();
  return { store: get('APP_ID'), open: get('APP_ID_OPEN') };
};
Given('the manifests of both flavours', function () {
  this.ids = EDITION_IDS();
  this.manifests = Object.fromEntries(['store', 'open'].map((e) => [e, sourceManifests(repo, e, this.ids)]));
  // The reader must see the files: the merged source holds the artwork provider with the edition's own authority.
  const nodes = (n) => [n, ...n.children.flatMap(nodes)];
  for (const edition of ['store', 'open']) {
    const authorities = this.manifests[edition].flatMap(nodes).filter((n) => n.tag === 'provider').map((n) => n.attrs.get('authorities'));
    assert.deepEqual(authorities, [`${this.ids[edition]}.artwork`]);
  }
});
When('they are inspected for shared user ids, queries and app groups', function () {
  this.isolation = { findings: [], schemes: {} };
  for (const edition of ['store', 'open']) {
    const schemes = new Set();
    for (const manifest of this.manifests[edition]) {
      const r = checkManifest(manifest, { edition, ids: this.ids });
      this.isolation.findings.push(...r.findings.map((f) => ({ edition, ...f })));
      for (const s of r.schemes) schemes.add(s);
    }
    this.isolation.schemes[edition] = schemes;
  }
  this.isolation.findings.push(...sharedSchemes(this.isolation.schemes.store, this.isolation.schemes.open));
  this.isolation.findings.push(...checkSourceEntitlements(repo, this.ids).findings);
});
Then('neither requests access to the storage or secure storage of the other', function () {
  assert.deepEqual(this.isolation.findings, []);
  assert.deepEqual([...this.isolation.schemes.store], ['golpo-plugin']);
  assert.deepEqual([...this.isolation.schemes.open], ['golpo-open-plugin']);
});
