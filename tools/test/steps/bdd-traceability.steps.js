import { Given, When, Then } from '@cucumber/cucumber';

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
Given('one scenario fails', pending());

// Actions (When)
When('{string} runs', pending(1));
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
Then('the summary shows the feature, the scenario, the failing step and the assertion message', pending());
Then('the result file is written to the documented path', pending());
