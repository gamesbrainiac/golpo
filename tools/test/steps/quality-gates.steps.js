import { Given } from '@cucumber/cucumber';

// Steps of the @quality-gates @tooling scenarios (task FND-501). Every step here is a stub that fails with
// "pending (<task id>)": the implementing task named in the scenario's @wip tag (FND-502 to FND-508 for the
// local gates and scripts, FND-701 to FND-712 for CircleCI) replaces the stub of each step it needs with a
// real one that drives the script against a fixture tree or a fake `gh`, and FND-710 removes the @wip tags
// of the scenarios that CircleCI then covers. Cucumber matches a step by its text whatever its keyword, so
// each text is registered once. Nothing here may run a full `make check` (use GOLPO_CHECK_STEPS or
// GOLPO_CHECK_ROOT with fixtures, as bdd-traceability.steps.js does).

const stub = (text, task) => {
  const pattern = new RegExp('^' + text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + '$');
  Given(pattern, () => {
    throw new Error(`pending (${task}): ${text}`);
  });
};

stub('a contributor commits a Dart file that is not formatted', 'FND-502');
stub('the commit is rejected and the message names the file and the command that fixes it', 'FND-502');
stub('staged content contains a string matching an API key pattern', 'FND-503');
stub('the commit is rejected and the file and line are reported without printing the secret', 'FND-503');
stub('the commit message is "fixed stuff"', 'FND-504');
stub('the commit is rejected with an example of a valid message', 'FND-504');
stub('a contributor pushes a branch with a failing unit test', 'FND-505');
stub('the push is blocked and the failing test is named', 'FND-505');
stub('a pull request introduces a static analysis warning', 'FND-701');
stub('the pipeline fails and the warning is shown in the job summary', 'FND-701');
stub('a commit made with hooks disabled is pushed in a pull request', 'FND-701');
stub('the pipeline applies the same checks and fails if they fail', 'FND-701');
stub('a pull request reduces `golpo_core` coverage to 80%', 'FND-506');
stub('the pipeline fails and reports the package, its coverage and the threshold', 'FND-506');
stub('a pull request touching `app/ios` breaks the iOS build', 'FND-704');
stub('the iOS job fails', 'FND-704');
stub('a pull request changes only documentation', 'FND-704');
stub('the iOS job is skipped', 'FND-704');
stub('a pull request adds a dependency with a licence not on the approved list', 'FND-507');
stub('the pipeline fails and names the package and licence', 'FND-507');
stub('the weekly audit finds a new high severity advisory for an existing dependency', 'FND-705');
stub('the scheduled run fails and opens or updates a tracking issue', 'FND-705');
stub('a pull request is titled "fixed stuff"', 'FND-711');
stub('the title check fails with an example of a valid title', 'FND-711');
stub('the repository settings script runs', 'FND-708');
stub('only squash merging is enabled and merged branches are deleted', 'FND-708');
stub('a commit that belongs to no merged pull request is pushed to main', 'FND-712');
stub('the main pipeline opens an issue naming the commit', 'FND-712');
stub('a pull request authored by an agent changes a coverage threshold', 'FND-707');
stub('the guardrail check fails until the owner account applies the `guardrail-ack` label', 'FND-707');
stub('a pull request deletes a test file or adds a skip marker without the `@wip` convention', 'FND-508');
stub('the pipeline fails and lists the affected tests', 'FND-508');
stub('a pull request changes 1200 non-generated lines without the override label', 'FND-706');
stub('the pipeline fails with the line count and the limit', 'FND-706');
stub('a pull request changes one Dart file and caches are warm', 'FND-709');
stub('the required non-iOS checks complete in under 10 minutes', 'FND-709');
