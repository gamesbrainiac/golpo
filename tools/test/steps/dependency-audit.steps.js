import { When, Then } from '@cucumber/cucumber';
import { mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import assert from 'node:assert/strict';

// Steps of features/quality-gates/dependency-and-licence-audit.feature "Disallowed licence" (FND-507).
// The "pull request" is a fixture dependency tree (a plugin lockfile that gains a GPL-licensed package) and
// "the pipeline" is the real licence audit command (tools/audit/licence-audit.mjs, the same step `make audit`
// and the CI audit job run) pointed at it with the repository's approved list. Nothing here reads the
// repository's own dependencies or touches the network.

const repo = join(dirname(fileURLToPath(import.meta.url)), '../../..');
const audit = join(repo, 'tools/audit/licence-audit.mjs');
const policy = join(repo, 'tools/audit/allowed-licences.txt');

When('a pull request adds a dependency with a licence not on the approved list', function () {
  this.repoDir = mkdtempSync(join(tmpdir(), 'golpo-audit-scenario-'));
  const lock = (extra) => JSON.stringify({
    name: 'fixture-plugin', lockfileVersion: 3,
    packages: { '': { name: 'fixture-plugin' }, 'node_modules/approved-lib': { version: '1.0.0', license: 'MIT' }, ...extra },
  });
  this.writeFile('plugins/fixture/package-lock.json', lock({ 'node_modules/copyleft-lib': { version: '2.3.4', license: 'GPL-3.0-only' } }));
  this.run('node', [audit, '--root', this.repoDir, '--policy', policy]);
});

Then('the pipeline fails and names the package and licence', function () {
  assert.equal(this.result.code, 1, `the licence audit must fail:\n${this.result.stdout}${this.result.stderr}`);
  assert.match(this.result.stdout, /FAIL npm:copyleft-lib 2\.3\.4 .*GPL-3\.0-only/);
  assert.doesNotMatch(this.result.stdout, /FAIL npm:approved-lib/);
});
