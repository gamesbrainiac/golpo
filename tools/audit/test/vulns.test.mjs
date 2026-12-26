// Vulnerability audit against fake npm and OSV servers on 127.0.0.1 (task FND-507): no real network.
// Run: node --test tools/audit/test/vulns.test.mjs
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { createServer } from 'node:http';
import { writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { after, describe, it } from 'node:test';
import { fileURLToPath } from 'node:url';
import { parsePolicy } from '../licences.mjs';
import { auditVulnerabilities, renderVulnReport } from '../vulns.mjs';
import { BSD3_TEXT, makeTree } from './fixture.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const servers = [];
after(() => servers.forEach((s) => s.close()));

/** A fake service on a free port; `handler(req, bodyText)` returns [status, json]. Records every request body. */
async function fake(handler) {
  const seen = [];
  const server = createServer((req, res) => {
    let body = '';
    req.on('data', (c) => (body += c));
    req.on('end', () => {
      seen.push({ method: req.method, url: req.url, body, headers: req.headers });
      const [status, json] = handler(req, body);
      res.writeHead(status, { 'content-type': 'application/json' });
      res.end(JSON.stringify(json));
    });
  });
  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  servers.push(server);
  return { url: `http://127.0.0.1:${server.address().port}`, seen };
}

const tree = () =>
  makeTree({
    dart: [{ name: 'darty', version: '1.2.3', licenceFiles: { LICENSE: BSD3_TEXT } }],
    npm: { 'plugins/p': [{ name: 'leaky', version: '2.0.0', license: 'MIT' }, { name: 'fine', version: '1.0.0', license: 'MIT' }] },
    gradle: [{ coordinate: 'com.example:lib:4.5.6', pomLicence: 'MIT' }],
  });
const policy = parsePolicy('allow MIT | x\n');
const options = (t, npm, osv) => ({ pubCache: t.pubCache, gradleHome: t.gradleHome, endpoints: { npm: `${npm}/bulk`, osv } });

const npmAnswer = (_req, body) => {
  const asked = JSON.parse(body);
  return [200, asked.leaky ? { leaky: [{ id: 1, url: 'https://github.com/advisories/GHSA-x', title: 'Leaky', severity: 'high' }, { id: 2, url: 'https://github.com/advisories/GHSA-y', title: 'Meh', severity: 'low' }] } : {}];
};
const osvAnswer = (req, body) => {
  if (req.url === '/v1/querybatch') {
    return [200, { results: JSON.parse(body).queries.map((q) => (q.package.name === 'darty' ? { vulns: [{ id: 'GHSA-dart' }] } : {})) }];
  }
  return [200, { id: 'GHSA-dart', summary: 'Darty overflow', database_specific: { severity: 'CRITICAL' } }];
};

describe('vulnerability audit with fake services', () => {
  it('reports high and critical advisories with package, version and severity, and exits 1', async () => {
    const t = tree();
    const npm = await fake(npmAnswer);
    const osv = await fake(osvAnswer);
    const result = await auditVulnerabilities(t.root, policy, options(t, npm.url, osv.url));
    const { text, code } = renderVulnReport(result);
    assert.equal(code, 1);
    assert.match(text, /FAIL npm:leaky 2\.0\.0 .*high .*GHSA-x/);
    assert.match(text, /note npm:leaky 2\.0\.0 .*low .*GHSA-y/);
    assert.match(text, /FAIL dart:darty 1\.2\.3 .*critical GHSA-dart/);
    assert.deepEqual(result.notRun, []);
  });

  it('is clean only when every service answered and found nothing', async () => {
    const t = tree();
    const npm = await fake(() => [200, {}]);
    const osv = await fake((req, body) => [200, req.url === '/v1/querybatch' ? { results: JSON.parse(body).queries.map(() => ({})) } : {}]);
    const { text, code } = renderVulnReport(await auditVulnerabilities(t.root, policy, options(t, npm.url, osv.url)));
    assert.equal(code, 0);
    assert.match(text, /PASS vulnerability audit: no high or critical advisories for 4 packages/);
  });

  it('sends only package names and versions, never the project or its path', async () => {
    const t = tree();
    const npm = await fake(npmAnswer);
    const osv = await fake(osvAnswer);
    await auditVulnerabilities(t.root, policy, options(t, npm.url, osv.url));
    const sent = [...npm.seen, ...osv.seen];
    assert.ok(sent.length >= 3);
    for (const s of sent) {
      assert.doesNotMatch(s.body + s.url, /golpo|repo|plugins\/p|golpo-audit-|nafiul/i);
      assert.equal(s.headers['user-agent'], 'golpo-audit');
    }
    assert.deepEqual(JSON.parse(npm.seen[0].body), { leaky: ['2.0.0'], fine: ['1.0.0'] });
    assert.deepEqual(JSON.parse(osv.seen[0].body).queries[0], { package: { name: 'darty', ecosystem: 'Pub' }, version: '1.2.3' });
  });

  it('says NOT RUN, never clean, when the network fails', async () => {
    const t = tree();
    const closed = await fake(() => [200, {}]);
    const dead = closed.url;
    servers.pop().close();
    const result = await auditVulnerabilities(t.root, policy, { ...options(t, dead, dead), timeoutMs: 2000 });
    const { text, code } = renderVulnReport(result);
    assert.equal(code, 3);
    assert.match(text, /NOT RUN npm: .*unreachable/);
    assert.match(text, /NOT RUN dart: .*unreachable/);
    assert.match(text, /NOT a clean result/);
    assert.doesNotMatch(text, /PASS/);
  });

  it('says NOT RUN for a service that answers an error, and still lists what the other one found', async () => {
    const t = tree();
    const npm = await fake(() => [503, {}]);
    const osv = await fake(osvAnswer);
    const { text, code } = renderVulnReport(await auditVulnerabilities(t.root, policy, options(t, npm.url, osv.url)));
    assert.equal(code, 1);
    assert.match(text, /NOT RUN npm: .*HTTP 503/);
    assert.match(text, /FAIL dart:darty/);
    assert.match(text, /part of the audit could not run/);
  });

  it('treats an advisory without a known severity as failing, not as fine', async () => {
    const t = tree();
    const npm = await fake(() => [200, { leaky: [{ id: 3, url: 'u', title: 't' }] }]);
    const osv = await fake((req, body) => [200, req.url === '/v1/querybatch' ? { results: JSON.parse(body).queries.map(() => ({})) } : {}]);
    const { text, code } = renderVulnReport(await auditVulnerabilities(t.root, policy, options(t, npm.url, osv.url)));
    assert.equal(code, 1);
    assert.match(text, /FAIL npm:leaky 2\.0\.0 .*unrated/);
  });
});

describe('vuln-audit command', () => {
  it('exits 3 and prints NOT RUN when the services cannot be reached', () => {
    const t = tree();
    const policyFile = join(t.root, 'policy.txt');
    writeFileSync(policyFile, 'allow MIT | x\n');
    const r = spawnSync('node', [join(here, '../vuln-audit.mjs'), '--root', t.root, '--policy', policyFile, '--pub-cache', t.pubCache, '--gradle-home', t.gradleHome, '--npm-url', 'http://127.0.0.1:1/bulk', '--osv-url', 'http://127.0.0.1:1', '--timeout-ms', '2000'], { encoding: 'utf8' });
    assert.equal(r.status, 3);
    assert.match(r.stdout, /NOT RUN vulnerability audit/);
    assert.doesNotMatch(r.stdout, /PASS/);
  });
});
