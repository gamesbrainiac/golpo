import { cpSync, existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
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

stub('the audit finds a new high severity advisory for an existing dependency', 'FND-705');
stub('the audit fails and names the dependency and the advisory', 'FND-705');

// "CI runs the same gates" (FND-701): the `static` job of .github/workflows/ci.yml, run on a fixture repository.
// The fixture holds the real Makefile, tools/check.sh and the real traceability check. Its format and analysis
// steps are small stand-ins (no Dart toolchain is needed) that print what the real tools print. The job's own
// command and its "Result lines" step are read out of ci.yml, so a change to either is what these steps run.
const repoRoot = join(dirname(fileURLToPath(import.meta.url)), '../../..');
const workflow = () => readFileSync(join(repoRoot, '.github/workflows/ci.yml'), 'utf8');
const JOB_LOG = '/tmp/golpo-ci/check.log';
const JOB_COMMAND = 'GOLPO_CHECK_STEPS=format,analyze,trace make check';
const staticJobStep = (name) => {
  const job = workflow().split(/^ {2}static:\n/m)[1].split(/^ {2}[a-z-]+:\n/m)[0];
  const m = job.match(new RegExp(`- name: ${name}\\n(?: {8}.*\\n)*? {8}run: \\|\\n((?: {10}.*\\n|\\n)+)`));
  assert.ok(m, `the static job has no step "${name}"`);
  return m[1].replace(/^ {10}/gm, '');
};

function staticJobFixture(world, { warning, malformedSpec }) {
  world.createFixtureRepo();
  for (const f of ['Makefile', 'tools/versions.env', 'tools/check.sh', 'tools/lib/toolchain.sh']) {
    mkdirSync(dirname(join(world.repoDir, f)), { recursive: true });
    cpSync(join(repoRoot, f), join(world.repoDir, f));
  }
  for (const f of ['trace.mjs', 'threat-trace.mjs', 'parse-feature.mjs', 'parse-spec.mjs', 'in-progress.mjs', 'normalise.mjs', 'compare.mjs']) {
    mkdirSync(join(world.repoDir, 'tools/trace'), { recursive: true });
    cpSync(join(repoRoot, 'tools/trace', f), join(world.repoDir, 'tools/trace', f));
  }
  mkdirSync(join(world.repoDir, 'tools/bdd'), { recursive: true });
  cpSync(join(repoRoot, 'tools/bdd/tags.mjs'), join(world.repoDir, 'tools/bdd/tags.mjs'));
  world.writeFile('.dart_tool/package_config.json', '{}\n');
  world.writeFile('tools/format.sh', '#!/usr/bin/env bash\necho "stand-in format step ran"\n');
  world.writeFile(
    'tools/analyze.sh',
    `#!/usr/bin/env bash\necho "stand-in analyze step ran"\n${
      warning
        ? "printf '%s\\n' 'Analyzing fixture...' '  warning - lib/main.dart:3:8 - Unused import: `x`; $(touch injected) ${{ secrets.TOKEN }} <b>bold</b> - unused_import' '1 issue found.'\nexit 1\n"
        : ''
    }`,
  );
  world.run('chmod', ['+x', 'tools/format.sh', 'tools/analyze.sh', 'tools/check.sh']);
  world.writeSpec(
    'demo',
    '### Requirement: Demo\nThe app SHALL demo.\n\n#### Scenario: Shown\n- **WHEN** a\n- **THEN** b\n',
    { change: 'chg' },
  );
  world.writeInProgress(['chg:demo']);
  if (!malformedSpec) world.writeFeature('demo', 'demo', '@demo @tooling\nFeature: Demo\n\n  Scenario: Shown\n    When a\n    Then b\n');
  world.run('git', ['add', '-A']);
  return world;
}

/** Runs the job's command, then its "Result lines" step against the log, as the hosted job does. */
function runStaticJob(world) {
  assert.ok(workflow().includes(JOB_COMMAND), 'the static job no longer runs ' + JOB_COMMAND);
  const r = world.run('bash', ['-c', `${JOB_COMMAND} 2>&1 | tee check.log; exit \${PIPESTATUS[0]}`], { env: { CI: '' } });
  const logPath = join(world.repoDir, 'check.log');
  const summaryPath = join(world.repoDir, 'summary.md');
  writeFileSync(summaryPath, '');
  const step = staticJobStep('Result lines').replaceAll(JOB_LOG, logPath);
  const summary = world.run('bash', ['-c', step], { env: { GITHUB_STEP_SUMMARY: summaryPath } });
  assert.equal(summary.code, 0, 'the result step itself must not fail: ' + summary.stderr);
  world.job = r;
  world.summary = readFileSync(summaryPath, 'utf8');
}

When('a push to main introduces a static analysis warning', function () {
  staticJobFixture(this, { warning: true });
  runStaticJob(this);
});
Then('the hosted run fails and the warning is shown in the job summary', function () {
  assert.notEqual(this.job.code, 0, 'the job command must fail on a warning');
  assert.match(this.summary, /^FAIL analyze$/m);
  assert.match(this.summary, /^PASS format$/m);
  assert.match(this.summary, /^ {2}warning - lib\/main\.dart:3:8 - Unused import/m, this.summary);
  // The lines are text from files: shown as plain text, never run, never markup.
  assert.ok(!existsSync(join(this.repoDir, 'injected')), 'a command inside an analyzer line was run');
  assert.ok(this.summary.includes('${{ secrets.TOKEN }}'), 'the analyzer line must stay literal text');
  assert.ok(!/[`<>&]/.test(this.summary.split('~~~text')[1]), 'markup characters must not reach the summary');
  assert.ok(this.summary.includes('~~~text') && this.summary.trimEnd().endsWith('~~~'), 'lines belong in a code fence');
  assert.ok(!this.summary.includes('Analyzing fixture'), 'only analyzer findings and formatter lines belong in it');
});

When('a commit made with hooks disabled is pushed to main', function () {
  staticJobFixture(this, { warning: false, malformedSpec: true });
  // A hook that would refuse the commit exists, and the commit is made with every hook turned off.
  this.writeFile('.git/hooks/pre-commit', '#!/bin/sh\nexit 1\n');
  this.run('chmod', ['+x', '.git/hooks/pre-commit']);
  gitIn(this, 'commit', '-q', '--no-verify', '-m', 'skip the hooks');
  assert.equal(this.result.code, 0, this.result.stderr);
  // The "push": the hosted job checks out the commit, which has no local hooks at all.
  runStaticJob(this);
});
Then('the hosted run applies the same format, analysis and traceability checks and fails if they fail', function () {
  assert.ok(this.job.stdout.includes('stand-in format step ran'));
  assert.ok(this.job.stdout.includes('stand-in analyze step ran'));
  assert.notEqual(this.job.code, 0, 'a scenario without a feature scenario must fail the run:\n' + this.job.stdout);
  assert.match(this.summary, /^PASS format$/m);
  assert.match(this.summary, /^PASS analyze$/m);
  assert.match(this.summary, /^FAIL trace$/m);
});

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
