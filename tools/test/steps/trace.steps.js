import { Given, When, Then } from '@cucumber/cucumber';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import assert from 'node:assert/strict';

// Steps of the traceability scenarios (task 2.6). They run the real
// tools/trace/trace.mjs against a fixture repository via --root.
const traceCli = join(dirname(fileURLToPath(import.meta.url)), '../../trace/trace.mjs');

const spec = (cap, names) =>
  `# ${cap} Specification\n\n## Requirements\n\n### Requirement: Behaviour\nText.\n\n` +
  names.map((n) => `#### Scenario: ${n}\n- **WHEN** x\n- **THEN** y\n`).join('\n');
// Every fixture feature carries a layer tag on its Feature line: a scenario with none fails the tag rule.
const feature = (cap, names, tag = '') =>
  `@tooling\nFeature: ${cap}\n\n` + names.map((n) => `  ${tag}\n  Scenario: ${n}\n    Given a thing\n`).join('\n');

function fixture(world) {
  if (!world.repoDir) world.createFixtureRepo();
}

Given('a spec for capability {string} has a scenario {string}', function (cap, name) {
  fixture(this);
  this.trace = { cap, name };
  this.writeSpec(cap, spec(cap, [name]));
});

Given('no feature scenario named {string} exists under {string}', function (name, dir) {
  fixture(this);
  this.writeFile(`${dir}other.feature`, feature(this.trace.cap, ['Something else']));
});

Given('every spec scenario has a matching feature scenario', function () {
  fixture(this);
  this.writeSpec('app-shell', spec('app-shell', ['Switching tabs', 'Opening settings']));
  this.writeFeature('app-shell', 'shell', feature('app-shell', ['Switching tabs', 'Opening settings']));
});

Given('a feature scenario has no matching spec scenario', function () {
  fixture(this);
  this.writeSpec('app-shell', spec('app-shell', ['Switching tabs']));
  this.writeFeature('app-shell', 'shell', feature('app-shell', ['Switching tabs', 'Unspecified extra']));
});

Given('the feature scenario is not tagged {string}', function (tag) {
  // The orphan fixture's feature scenario carries no tags at all, so nothing to do.
  assert.ok(!this.readFixtureHasTag?.(tag));
});

When('the traceability check runs', function () {
  fixture(this);
  this.run(process.execPath, [traceCli, '--root', this.repoDir]);
});

Then('the check exits non-zero', function () {
  this.assertFailed();
});

Then('the check exits zero', function () {
  this.assertExitCode(0);
});

Then('the check reports {string}', function (text) {
  this.assertOutputContains(text);
});

Then('the check prints the covered count per capability', function () {
  this.assertOutputContains('app-shell');
  assert.match(this.result.stdout, /app-shell\s+2\s+2\s+0\s+0\s+0/);
});

Then('the check reports the feature scenario as a warning', function () {
  this.assertOutputContains('Warnings:');
  this.assertOutputContains('Unspecified extra');
});
