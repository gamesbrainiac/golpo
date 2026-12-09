import { existsSync, readFileSync, symlinkSync } from 'node:fs';
import assert from 'node:assert/strict';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { Given, When, Then } from '@cucumber/cucumber';

const REPO = join(dirname(fileURLToPath(import.meta.url)), '..', '..', '..');
const FIXTURE_ERROR = 'expected the fixture total to be 2 but it was 1';

// Every step is pending until tasks 2.2 to 2.8 implement the behaviour.
// 2.2 domain runner, 2.3 widget wiring, 2.4 make bdd, 2.5 parsers,
// 2.6 trace comparison, 2.7 wip/host/owner-run, 2.8 make check.
// Cucumber checks handler arity against the number of expression parameters,
// so build a pending handler that declares one argument per parameter.
const pending = (n = 0) => Object.defineProperty(() => 'pending', 'length', { value: n });

// Preconditions (Given)
Given('a feature file with one passing scenario', pending());
Given('a feature scenario that uses a step with no step definition', pending());
Given('a spec for capability {string} has a scenario {string}', pending(2));
Given('no feature scenario named {string} exists under {string}', pending(2));
Given('every spec scenario has a matching feature scenario', pending());
Given('a capability of an active change is not listed as in progress', pending());
Given('that capability has no feature files', pending());
Given('a feature scenario has no matching spec scenario', pending());
Given('the feature scenario is not tagged {string}', pending(1));
Given('a scenario tagged {string}', pending(1));
Given("a capability's change is archived", pending());
Given('one of its scenarios is still tagged {string}', pending(1));
Given('an implementation task is submitted for a capability that has no feature files', pending());
Given('two step definitions match the same step text', pending());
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

// Actions (When)
// Only "make bdd" is implemented so far; it runs the real Makefile target against the
// fixture (tooling suite only, fixture steps only) so the fixture never runs the repo's features.
When('{string} runs', function (command) {
  if (command !== 'make bdd') return 'pending';
  this.run('make', ['-C', REPO, 'bdd'], {
    env: {
      GOLPO_BDD_ROOT: this.repoDir,
      GOLPO_BDD_SUITES: 'tooling',
      GOLPO_BDD_TOOLING_IMPORT: join(this.repoDir, 'steps/*.js'),
    },
  });
});
When('{string} runs with GOLPO_IN_CONTAINER=1', pending(1));

When('the traceability check runs', pending());
// Outcomes (Then)
Then('the scenario is executed and reported by name as passed', pending());
Then('{string} fails', pending(1));
Then('{string} does not fail', pending(1));
Then('{string} skips the scenario', pending(1));
Then('the output names the feature file, the scenario and the undefined step', pending());
Then('the output names both step definitions', pending());
Then('the check exits non-zero', pending());
Then('the check exits zero', pending());
Then('the check fails', pending());
Then('the check reports {string}', pending(1));
Then('the check prints the covered count per capability', pending());
Then('the check does not report its scenarios as missing', pending());
Then('the check reports the feature scenario as a warning', pending());
Then('the traceability report lists the scenario under deferred with the task id {string}', pending(1));
Then('the scenario is reported as host-only', pending());
Then('the report lists the scenario as owner-run', pending());
Then('the task cannot pass {string}', pending(1));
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
