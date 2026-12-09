import { existsSync, readFileSync, symlinkSync } from 'node:fs';
import assert from 'node:assert/strict';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { Given, When, Then } from '@cucumber/cucumber';

const REPO = join(dirname(fileURLToPath(import.meta.url)), '..', '..', '..');
const FIXTURE_ERROR = 'expected the fixture total to be 2 but it was 1';
const EXECUTED = 'the fixture step was executed';
const TRACE_CLI = join(REPO, 'tools/trace/trace.mjs');

const SPEC = (name) =>
  `# fixture-cap Specification\n\n## Requirements\n\n### Requirement: Behaviour\nText.\n\n#### Scenario: ${name}\n- **WHEN** x\n- **THEN** y\n`;

/** Fixture repo with a @tooling feature whose only step fails if it is ever executed. */
function taggedFixture(world, tagLine, { step = 'the fixture step runs', stepFiles } = {}) {
  world.createFixtureRepo();
  symlinkSync(join(REPO, 'tools/node_modules'), join(world.repoDir, 'node_modules'));
  world.writeFeature(
    'fixture-cap',
    'tagged',
    `@fixture-cap @tooling
Feature: Fixture feature
  ${tagLine}
  Scenario: Tagged fixture scenario
    Given ${step}
`,
  );
  const files = stepFiles ?? {
    'fixture.steps.js': `Given('the fixture step runs', function () { assert.fail(${JSON.stringify(EXECUTED)}); });`,
  };
  for (const [name, body] of Object.entries(files)) {
    world.writeFile(
      `steps/${name}`,
      `import assert from 'node:assert/strict';\nimport { Given } from '@cucumber/cucumber';\n${body}\n`,
    );
  }
}

/** The tooling-suite result of the fixture scenario from build/bdd/results.json. */
function fixtureResult(world) {
  const doc = JSON.parse(readFileSync(join(world.repoDir, 'build/bdd/results.json'), 'utf8'));
  return doc.suites[0].results.find((r) => r.scenario === 'Tagged fixture scenario');
}

const CHECK_SH = join(REPO, 'tools/check.sh');

function ensureFixture(world) {
  if (!world.repoDir) world.createFixtureRepo();
}

const specWithScenario = (cap, name) =>
  `# ${cap} Specification\n\n## Requirements\n\n### Requirement: Behaviour\nText.\n\n#### Scenario: ${name}\n- **WHEN** x\n- **THEN** y\n`;

// Preconditions (Given)
// A change spec for a capability that is not listed in tools/trace/in-progress.txt.
Given('a capability of an active change is not listed as in progress', function () {
  ensureFixture(this);
  this.notEnforced = { cap: 'drafted-cap', name: 'Behaviour not yet written as features' };
  this.writeSpec(this.notEnforced.cap, specWithScenario(this.notEnforced.cap, this.notEnforced.name), {
    change: 'drafted-change',
  });
});
Given('that capability has no feature files', function () {
  ensureFixture(this);
  assert.ok(!existsSync(join(this.repoDir, 'features')), 'the fixture must not have a features/ directory');
});
// A change spec listed in-progress with no feature files: the check must fail.
Given('an implementation task is submitted for a capability that has no feature files', function () {
  ensureFixture(this);
  this.writeSpec('build-cap', specWithScenario('build-cap', 'Behaviour without features'), { change: 'build-change' });
  this.writeInProgress(['build-change:build-cap']);
});
// Fixture repo with one @tooling feature whose step fails with a known assertion message.
// Its step file imports cucumber through a node_modules symlink to tools/node_modules.
Given('one scenario fails', function () {
  this.createFixtureRepo();
  symlinkSync(join(REPO, 'tools/node_modules'), join(this.repoDir, 'node_modules'));
  this.writeFeature(
    'fixture-cap',
    'failing',
    `@fixture-cap @tooling
Feature: Fixture feature
  Scenario: Fixture scenario that fails
    Given the fixture total is 1
    Then the fixture total should be 2
`,
  );
  this.writeFile(
    'steps/fixture.steps.js',
    `import assert from 'node:assert/strict';
import { Given, Then } from '@cucumber/cucumber';
Given('the fixture total is {int}', function (n) { this.total = this.total ?? n; });
Then('the fixture total should be {int}', function (n) { assert.fail(${JSON.stringify(FIXTURE_ERROR)}); });
`,
  );
});

// Deferral tags. The fixture's only step fails if it runs, so a skip is proven by a green run.
// The fixture also has an in-progress spec so that `make trace` enforces (and lists) the scenario.
Given('a scenario tagged {string}', function (tagLine) {
  taggedFixture(this, tagLine);
  this.writeSpec('fixture-cap', SPEC('Tagged fixture scenario'), { change: 'fixture-change' });
  this.writeInProgress(['fixture-change:fixture-cap']);
});
Given("a capability's change is archived", function () {
  taggedFixture(this, '');
  this.writeSpec('fixture-cap', SPEC('Tagged fixture scenario'));
  this.expectInOutput = ['Tagged fixture scenario', 'archived'];
});
Given('one of its scenarios is still tagged {string}', function (tag) {
  // A bare "@wip" also lacks a task id; give it one so only the archive rule is under test.
  const tagLine = tag === '@wip' ? '@wip @FND-999' : tag;
  this.writeFeature(
    'fixture-cap',
    'tagged',
    `@fixture-cap @tooling
Feature: Fixture feature
  ${tagLine}
  Scenario: Tagged fixture scenario
    Given the fixture step runs
`,
  );
});

// Features, undefined and ambiguous steps.
Given('a feature file with one passing scenario', function () {
  taggedFixture(this, '', {
    step: 'the fixture step passes',
    stepFiles: { 'fixture.steps.js': "Given('the fixture step passes', function () { assert.ok(true); });" },
  });
});
Given('a feature scenario that uses a step with no step definition', function () {
  taggedFixture(this, '', {
    step: 'the fixture step has no definition',
    stepFiles: { 'fixture.steps.js': "Given('some other step', function () { assert.ok(true); });" },
  });
});
Given('two step definitions match the same step text', function () {
  const same = "Given('the fixture step is defined twice', function () { assert.ok(true); });";
  taggedFixture(this, '', { step: 'the fixture step is defined twice', stepFiles: { 'one.steps.js': same, 'two.steps.js': same } });
});

// Actions (When)
// Only "make bdd" is implemented so far; it runs the real Makefile target against the
// fixture (tooling suite only, fixture steps only) so the fixture never runs the repo's features.
function makeBdd(world, extraEnv = {}) {
  world.run('make', ['-C', REPO, 'bdd'], {
    env: {
      GOLPO_BDD_ROOT: world.repoDir,
      GOLPO_BDD_SUITES: 'tooling',
      GOLPO_BDD_TOOLING_IMPORT: join(world.repoDir, 'steps/*.js'),
      GOLPO_IN_CONTAINER: '',
      ...extraEnv,
    },
  });
}
When('{string} runs', function (command) {
  assert.equal(command, 'make bdd');
  makeBdd(this);
});
When('{string} runs with GOLPO_IN_CONTAINER=1', function (command) {
  assert.equal(command, 'make bdd');
  makeBdd(this, { GOLPO_IN_CONTAINER: '1' });
});

// Outcomes (Then)
Then('the scenario is executed and reported by name as passed', function () {
  this.assertExitCode(0);
  const result = fixtureResult(this); // the result file lists every scenario by name
  assert.equal(result.status, 'passed');
  this.assertOutputContains('1 passed');
});
Then('{string} fails', function (command) {
  assert.equal(command, 'make bdd');
  this.assertFailed();
});
Then('{string} does not fail', function (command) {
  assert.equal(command, 'make bdd');
  this.assertExitCode(0);
});
Then('{string} skips the scenario', function (command) {
  assert.equal(command, 'make bdd');
  this.assertExitCode(0);
  this.assertOutputLacks(EXECUTED);
  const result = fixtureResult(this);
  assert.ok(['deferred', 'owner-run', 'host-skipped'].includes(result.status), `status was ${result.status}`);
});
Then('the output names the feature file, the scenario and the undefined step', function () {
  this.assertOutputContains('features/fixture-cap/tagged.feature');
  this.assertOutputContains('Tagged fixture scenario');
  this.assertOutputContains('Given the fixture step has no definition');
});
Then('the output names both step definitions', function () {
  this.assertOutputContains('one.steps.js');
  this.assertOutputContains('two.steps.js');
});
Then('the check fails', function () {
  this.assertExitCode(1);
  for (const text of this.expectInOutput ?? []) this.assertOutputContains(text);
});
Then('the check does not report its scenarios as missing', function () {
  const { cap, name } = this.notEnforced;
  this.assertExitCode(0);
  this.assertOutputContains('not yet enforced');
  this.assertOutputContains(`${cap} (drafted-change)`);
  this.assertOutputLacks(`${cap}: ${name}`);
  this.assertOutputLacks('Missing feature scenarios:');
});
Then('the traceability report lists the scenario under deferred with the task id {string}', function (taskId) {
  const doc = fixtureResult(this);
  assert.equal(doc.status, 'deferred');
  assert.equal(doc.taskId, taskId);
  this.assertOutputContains(`${taskId}:`); // make bdd groups deferred scenarios by task id
  this.run(process.execPath, [TRACE_CLI, '--root', this.repoDir]);
  this.assertExitCode(0);
  this.assertOutputContains('Deferred (@wip), 1');
  this.assertOutputContains(`Tagged fixture scenario [${taskId}]`);
});
Then('the scenario is reported as host-only', function () {
  assert.equal(fixtureResult(this).status, 'host-skipped');
  this.assertOutputContains('host-only');
});
Then('the report lists the scenario as owner-run', function () {
  assert.equal(fixtureResult(this).status, 'owner-run');
  this.assertOutputContains('Owner-run');
});
Then('the task cannot pass {string}', function (command) {
  assert.equal(command, 'make check');
  this.run(CHECK_SH, [], { env: { GOLPO_CHECK_STEPS: 'trace', GOLPO_CHECK_ROOT: this.repoDir } });
  this.assertFailed();
  assert.match(this.result.stdout, /^FAIL trace$/m, this.result.stdout);
});
Then('the summary shows the feature, the scenario, the failing step and the assertion message', function () {
  this.assertFailed();
  this.assertOutputContains('Fixture feature');
  this.assertOutputContains('Fixture scenario that fails');
  this.assertOutputContains('Then the fixture total should be 2');
  this.assertOutputContains(FIXTURE_ERROR);
});
Then('the result file is written to the documented path', function () {
  const file = join(this.repoDir, 'build/bdd/results.json');
  assert.ok(existsSync(file), `missing ${file}`);
  const doc = JSON.parse(readFileSync(file, 'utf8'));
  assert.equal(doc.summary.failed, 1);
  const [suite] = doc.suites;
  assert.equal(suite.suite, 'tooling');
  assert.equal(suite.results[0].capability, 'fixture-cap');
  assert.equal(suite.results[0].failingStep, 'Then the fixture total should be 2');
  assert.ok(suite.results[0].message.includes(FIXTURE_ERROR));
});
