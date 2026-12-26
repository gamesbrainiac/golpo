import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import assert from 'node:assert/strict';
import { After, Given, Then, When } from '@cucumber/cucumber';
import { createFixture } from '../../build-check/test/fixture.mjs';
import { createFixture as createPushFixture } from '../../push-report/test/fixture.mjs';
import { fixture as repoSettingsFixture } from '../../ci/test/repo-settings-fixture.mjs';

// Steps of the @quality-gates @tooling scenarios (task FND-501). Every step here is a stub that fails with
// "pending (<task id>)": the implementing task named in the scenario's @wip tag (FND-502 to FND-508 for the
// local gates and scripts, FND-701 to FND-708 for the hosted run, the build check and the push report) replaces the stub of each step it needs with a
// real one that drives the script against a fixture tree or a fake `gh`, and removes the @wip tag of
// the scenario it makes pass. Cucumber matches a step by its text whatever its keyword, so
// each text is registered once. Nothing here may run a full `make check` (use GOLPO_CHECK_STEPS or
// GOLPO_CHECK_ROOT with fixtures, as bdd-traceability.steps.js does).

const stub = (text, task) => {
  const pattern = new RegExp('^' + text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + '$');
  Given(pattern, () => {
    throw new Error(`pending (${task}): ${text}`);
  });
};

stub('a contributor pushes a branch with a failing unit test', 'FND-505');
stub('the push is blocked and the failing test is named', 'FND-505');
stub('a push to main introduces a static analysis warning', 'FND-701');
stub('the hosted run fails and the warning is shown in the job summary', 'FND-701');
stub('a commit made with hooks disabled is pushed to main', 'FND-701');
stub('the hosted run applies the same format, analysis and traceability checks and fails if they fail', 'FND-701');
stub('the audit finds a new high severity advisory for an existing dependency', 'FND-705');
stub('the audit fails and names the dependency and the advisory', 'FND-705');

// "Skipped or deleted tests" (FND-508): tools/guardrails/test-removal.mjs against a fixture repository whose
// `main` holds tests and whose branch deletes a test file, skips a test and adds a new @wip scenario.
const detector = join(dirname(fileURLToPath(import.meta.url)), '../../guardrails/test-removal.mjs');
const gitIn = (world, ...args) =>
  world.run('git', ['-c', 'user.name=t', '-c', 'user.email=t@example.com', '-c', 'commit.gpgsign=false', ...args]);
const dartFile = (skip) =>
  `void main() {\n  test('adds', () {});\n  test('subtracts', () {}${skip ? ", skip: 'later'" : ''});\n}\n`;

When('a change deletes a test file or adds a skip marker without the `@wip` convention', function () {
  this.createFixtureRepo();
  gitIn(this, 'checkout', '-q', '-b', 'main');
  this.writeFile('packages/core/test/math_test.dart', dartFile(false));
  this.writeFile('packages/core/test/old_test.dart', "void main() {\n  test('old behaviour', () {});\n}\n");
  this.writeFile('features/x/f.feature', 'Feature: F\n\n  Scenario: Existing\n    Given a\n');
  gitIn(this, 'add', '-A');
  gitIn(this, 'commit', '-q', '-m', 'base');
  gitIn(this, 'checkout', '-q', '-b', 'change');
  this.writeFile('packages/core/test/math_test.dart', dartFile(true));
  this.writeFile(
    'features/x/f.feature',
    'Feature: F\n\n  Scenario: Existing\n    Given a\n\n  @wip @FND-1\n  Scenario: Brand new\n    Given b\n',
  );
  gitIn(this, 'rm', '-q', 'packages/core/test/old_test.dart');
  gitIn(this, 'add', '-A');
  gitIn(this, 'commit', '-q', '-m', 'change');
  this.run('node', [detector, '--base', 'main']);
});

Then('the check fails and lists the affected tests', function () {
  this.assertExitCode(1);
  const lines = this.result.stdout.trim().split('\n');
  assert.deepEqual(lines, [
    'packages/core/test/old_test.dart:2: deleted test file: old behaviour',
    "packages/core/test/math_test.dart:3: added skip marker skip:: subtracts",
    'test-removal: 2 finding(s)',
  ]);
});

// "Build verification" (FND-704): `make build-check` (tools/build-check/run.mjs) against a fixture repository whose pretend
// `make` writes the artefacts and, when asked, breaks the iOS build. No real build runs.
let buildCheckFixture = null;
After(function () {
  buildCheckFixture?.cleanup();
  buildCheckFixture = null;
});

When(/^a change touching `app\/ios` breaks the iOS build$/, function () {
  buildCheckFixture = createFixture();
  buildCheckFixture.write('app/ios/Runner/AppDelegate.swift', '// a change that breaks the build\n');
  buildCheckFixture.commit();
  this.result = buildCheckFixture.run({}, { 'build-ios-store': { status: 65 } });
});

Then('the build check fails and names iOS', function () {
  assert.equal(this.result.code, 1, this.result.out);
  assert.ok(this.result.lines.some((l) => /^FAIL\s+ios store\s/.test(l)), this.result.out);
});

When('a change touches only documentation', function () {
  buildCheckFixture = createFixture();
  buildCheckFixture.write('docs/ci.md', '# only documentation changed\n');
  buildCheckFixture.commit();
  this.result = buildCheckFixture.run();
});

Then('the build check reports the iOS build as skipped', function () {
  assert.equal(this.result.code, 0, this.result.out);
  assert.ok(this.result.lines.some((l) => /^SKIP\s+ios store\s.*not needed, because only documentation/.test(l)), this.result.out);
  assert.deepEqual(buildCheckFixture.calls(), []);
});

// "Guardrail files are flagged" and "Merge conventions" (FND-707): `make push-report` (tools/push-report/run.mjs) against a
// fixture repository whose `main` holds a coverage threshold and whose branch lowers it or has a bad commit subject.
let pushFixture = null;
After(function () {
  pushFixture?.cleanup();
  pushFixture = null;
});

When('a commit to be pushed changes a coverage threshold', function () {
  pushFixture = createPushFixture();
  pushFixture.write('tools/coverage/thresholds.json', '{\n  "golpo_core": 80,\n  "app": 70\n}\n');
  pushFixture.commit('chore: lower a threshold');
  this.pushReport = pushFixture.report();
});

Then('the push report names the file and does not hold up the push', function () {
  assert.equal(this.pushReport.code, 0, this.pushReport.out);
  assert.match(this.pushReport.out, /WEAKENED\s+tools\/coverage\/thresholds\.json/);
});

When('a commit to be pushed has the subject {string}', function (subject) {
  pushFixture = createPushFixture();
  pushFixture.commit(subject);
  this.pushReport = pushFixture.report();
});

Then('the push report fails with an example of a valid subject', function () {
  assert.equal(this.pushReport.code, 1, this.pushReport.out);
  assert.match(this.pushReport.out, /fixed stuff/);
  assert.match(this.pushReport.out, /A valid subject looks like: feat\(player\): add the sleep timer \(PLY-123\)/);
});

// "Squash merge only" (FND-708): tools/ci/repo-settings.sh --apply against a fake `gh` that holds a repository
// with all three merge methods on; the owner's typed confirmation is given on stdin. Nothing reaches GitHub.
let repoSettings = null;
After(function () {
  repoSettings?.cleanup();
  repoSettings = null;
});

When('the repository settings script runs', function () {
  repoSettings = repoSettingsFixture();
  const r = repoSettings.run(['--apply', '--repo', 'o/r'], { input: 'o/r\n' });
  assert.equal(r.code, 0, r.out + r.err);
});

Then('only squash merging is enabled and merged branches are deleted', function () {
  // squash, merge commit, rebase, delete branch on merge
  assert.equal(repoSettings.state(), 'true false false true');
});
