import { Given, When, Then } from '@cucumber/cucumber';
import { spawnSync } from 'node:child_process';
import { existsSync, mkdtempSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import assert from 'node:assert/strict';
import { FLAVOURS, checkArtefact } from '../../release/guard/guard.mjs';
import { apkFiles, zip } from '../../release/test/guard-fixture.mjs';

// Steps of the @build-flavours @tooling scenarios (task OPN-101). Every step here is a stub that fails
// with "pending (OPN-114)": the implementing tasks of add-open-distribution (OPN-103, OPN-111 to OPN-113,
// OPN-116, OPN-117 and later) replace the stub of each step they need with a real one, and OPN-114
// removes the @wip tags of the scenarios that then pass. Cucumber matches a step by its text whatever its
// keyword, so each text is registered once.

const stub = (text, pattern) => Given(new RegExp(pattern), () => {
  throw new Error(`pending (OPN-114): ${text}`);
});

stub("the build check inspects the application or bundle id of each", "^the build check inspects the application or bundle id of each$");
stub("it reports a separate result for the open Android build and test run", "^it reports a separate result for the open Android build and test run$");
stub("it reports a separate result for the store Android build and test run", "^it reports a separate result for the store Android build and test run$");
stub("a built open package and a built store package", "^a built open package and a built store package$");
stub("a change that breaks only the open flavour", "^a change that breaks only the open flavour$");
stub("a clean checkout", "^a clean checkout$");
stub("a developer runs the build for the \"open\" flavour", "^a developer runs the build for the \"([^\"]*)\" flavour$");
stub("a device that has the store build with a library", "^a device that has the store build with a library$");
stub("the build check runs on it", "^the build check runs on it$");
stub("both appear with the names \"Golpo\" and \"Golpo Open\"", "^both appear with the names \"([^\"]*)\" and \"([^\"]*)\"$");
stub("both apps are on the home screen", "^both apps are on the home screen$");
stub("each command succeeds", "^each command succeeds$");
stub("each produces the artefact the document names", "^each produces the artefact the document names$");
stub("it names the open flavour", "^it names the open flavour$");
stub("neither replaced the other", "^neither replaced the other$");
stub("neither requests access to the storage or secure storage of the other", "^neither requests access to the storage or secure storage of the other$");
stub("a change to be pushed", "^a change to be pushed$");
stub("the app is produced as the open edition with the open identity", "^the app is produced as the open edition with the open identity$");
stub("the check fails and names the missing size \"xxhdpi\"", "^the check fails and names the missing size \"([^\"]*)\"$");
stub("the commands of docs/flavours.md are executed", "^the commands of docs\\/flavours\\.md are executed$");
stub("the icon check runs", "^the icon check runs$");
stub("the manifests of both flavours", "^the manifests of both flavours$");
stub("the open build starts with an empty library and empty settings", "^the open build starts with an empty library and empty settings$");
stub("the open icon carries a visible shape or text badge that the store icon lacks", "^the open icon carries a visible shape or text badge that the store icon lacks$");
stub("the open icon set lacks the density \"xxhdpi\"", "^the open icon set lacks the density \"([^\"]*)\"$");
stub("the open id ends in \".open\"", "^the open id ends in \"([^\"]*)\"$");
stub("the owner compares the two icons", "^the owner compares the two icons$");
stub("the owner installs and opens the open build", "^the owner installs and opens the open build$");
stub("the owner looks at the home screen", "^the owner looks at the home screen$");
stub("the build check fails", "^the build check fails$");
stub("the build check runs", "^the build check runs$");
stub("the store build and the open build are installed on one device", "^the store build and the open build are installed on one device$");
stub("the store id does not", "^the store id does not$");
stub("they are inspected for shared user ids, queries and app groups", "^they are inspected for shared user ids, queries and app groups$");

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
    + '--dart-define=GOLPO_STORE_SAFE=true test/flavour/no_releases_requests_test.dart'],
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
