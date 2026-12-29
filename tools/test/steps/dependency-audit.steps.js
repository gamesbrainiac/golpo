import { When, Then } from '@cucumber/cucumber';
import { mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { createServer } from 'node:http';
import { spawn } from 'node:child_process';
import { makeTree } from '../../audit/test/fixture.mjs';
import assert from 'node:assert/strict';

// Steps of features/quality-gates/dependency-and-licence-audit.feature "Disallowed licence" (FND-507).
// The "change" is a fixture dependency tree (a plugin lockfile that gains a GPL-licensed package) and
// "the audit" is the real licence audit command (tools/audit/licence-audit.mjs, the step `make audit` runs) pointed at it with the repository's approved list. Nothing here reads the
// repository's own dependencies or touches the network.

const repo = join(dirname(fileURLToPath(import.meta.url)), '../../..');
const audit = join(repo, 'tools/audit/licence-audit.mjs');
const policy = join(repo, 'tools/audit/allowed-licences.txt');

When('a change adds a dependency with a licence not on the approved list', function () {
  this.repoDir = mkdtempSync(join(tmpdir(), 'golpo-audit-scenario-'));
  const lock = (extra) => JSON.stringify({
    name: 'fixture-plugin', lockfileVersion: 3,
    packages: { '': { name: 'fixture-plugin' }, 'node_modules/approved-lib': { version: '1.0.0', license: 'MIT' }, ...extra },
  });
  this.writeFile('plugins/fixture/package-lock.json', lock({ 'node_modules/copyleft-lib': { version: '2.3.4', license: 'GPL-3.0-only' } }));
  this.run('node', [audit, '--root', this.repoDir, '--policy', policy]);
});

Then('the audit fails and names the package and licence', function () {
  assert.equal(this.result.code, 1, `the licence audit must fail:\n${this.result.stdout}${this.result.stderr}`);
  assert.match(this.result.stdout, /FAIL npm:copyleft-lib 2\.3\.4 .*GPL-3\.0-only/);
  assert.doesNotMatch(this.result.stdout, /FAIL npm:approved-lib/);
});

// Steps of "New advisory for an existing dependency" (FND-705). The dependency is already in a fixture lockfile
// with an approved licence; a fake advisory service on 127.0.0.1 (no real request) reports a high severity advisory
// for it, and "the audit" is the real vulnerability audit command (tools/audit/vuln-audit.mjs, the second step of
// `make audit`) pointed at the fake service.
const vulnAudit = join(repo, 'tools/audit/vuln-audit.mjs');

function listen(handler) {
  const server = createServer((req, res) => {
    let body = '';
    req.on('data', (c) => (body += c));
    req.on('end', () => {
      const [status, json] = handler(req, body);
      res.writeHead(status, { 'content-type': 'application/json' });
      res.end(JSON.stringify(json));
    });
  });
  return new Promise((resolve) => server.listen(0, '127.0.0.1', () => resolve(server)));
}

When('the audit finds a new high severity advisory for an existing dependency', async function () {
  const tree = makeTree({ npm: { 'plugins/fixture': [{ name: 'existing-lib', version: '1.4.0', license: 'MIT' }] } });
  const npm = await listen((_req, body) => [
    200,
    JSON.parse(body)['existing-lib']
      ? { 'existing-lib': [{ id: 1, url: 'https://github.com/advisories/GHSA-fake-0001', title: 'Prototype pollution', severity: 'high' }] }
      : {},
  ]);
  const osv = await listen(() => [200, { results: [] }]);
  const url = (s) => `http://127.0.0.1:${s.address().port}`;
  const args = [vulnAudit, '--root', tree.root, '--policy', policy, '--pub-cache', tree.pubCache, '--gradle-home', tree.gradleHome,
    '--npm-url', `${url(npm)}/bulk`, '--osv-url', url(osv), '--timeout-ms', '5000'];
  try {
    this.result = await new Promise((resolve) => {
      const child = spawn('node', args, { env: process.env });
      let stdout = '';
      let stderr = '';
      child.stdout.on('data', (c) => (stdout += c));
      child.stderr.on('data', (c) => (stderr += c));
      child.on('close', (code) => resolve({ code: code ?? -1, stdout, stderr }));
    });
  } finally {
    npm.close();
    osv.close();
  }
});

Then('the audit fails and names the dependency and the advisory', function () {
  assert.equal(this.result.code, 1, `the vulnerability audit must fail:\n${this.result.stdout}${this.result.stderr}`);
  assert.match(this.result.stdout, /FAIL npm:existing-lib 1\.4\.0 .*high .*GHSA-fake-0001/);
});
