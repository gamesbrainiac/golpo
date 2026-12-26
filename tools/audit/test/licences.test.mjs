// Licence audit against fixture dependency trees (task FND-507).
// Run: node --test tools/audit/test/licences.test.mjs
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { describe, it } from 'node:test';
import { fileURLToPath } from 'node:url';
import { auditLicences, detectLicences, evaluateSpdx, parsePolicy, renderReport } from '../licences.mjs';
import { BSD3_TEXT, GIBBERISH_TEXT, GPL_TEXT, MIT_TEXT, MPL_TEXT, makeTree } from './fixture.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const POLICY = `
allow MIT | permissive
allow BSD-3-Clause | permissive
allow Apache-2.0 | permissive with a patent grant
`;
const audit = (tree, policyText = POLICY) =>
  auditLicences(tree.root, parsePolicy(policyText), { pubCache: tree.pubCache, gradleHome: tree.gradleHome });
const byName = (results, name) => results.find((r) => r.name === name);

describe('licence audit of a fixture tree', () => {
  it('approves allowed licences of Dart and npm packages and reports counts', () => {
    const tree = makeTree({
      dart: [
        { name: 'alpha', version: '1.0.0', licenceFiles: { LICENSE: BSD3_TEXT } },
        { name: 'beta', version: '2.0.0', licenceFiles: { LICENSE: MIT_TEXT } },
      ],
      npm: { 'packages/sdk': [{ name: 'left-pad', version: '1.3.0', license: 'MIT' }, { name: 'tsc', version: '5.0.0', license: 'Apache-2.0', dev: true }] },
    });
    const results = audit(tree);
    assert.deepEqual(results.map((r) => r.status), ['approved', 'approved', 'approved', 'approved']);
    assert.equal(byName(results, 'tsc').scope, 'development');
    assert.equal(byName(results, 'left-pad').scope, 'runtime');
    const report = renderReport(results);
    assert.match(report, /4 dependencies/);
    assert.match(report, /\n\s+2\s+MIT\n/);
    assert.match(report, /PASS licence audit/);
  });

  it('fails a disallowed licence and names the package and the licence', () => {
    const tree = makeTree({
      dart: [{ name: 'viral', version: '3.1.0', licenceFiles: { LICENSE: GPL_TEXT } }],
      npm: { 'plugins/a': [{ name: 'copyleft-lib', version: '1.0.0', license: 'GPL-3.0-only' }] },
    });
    const results = audit(tree);
    assert.equal(byName(results, 'viral').status, 'disallowed');
    assert.equal(byName(results, 'copyleft-lib').status, 'disallowed');
    const report = renderReport(results);
    assert.match(report, /FAIL dart:viral 3\.1\.0 .*GPL/);
    assert.match(report, /FAIL npm:copyleft-lib 1\.0\.0 .*GPL-3\.0-only/);
    assert.match(report, /FAIL licence audit/);
  });

  it('does not mistake the MPL text, which names the GPL, for a GPL licence', () => {
    assert.deepEqual(detectLicences(MPL_TEXT), ['MPL-2.0']);
  });

  it('fails a package with no licence file, an unrecognised one, or no licence field: never approved', () => {
    const tree = makeTree({
      dart: [
        { name: 'nofile', version: '1.0.0', licenceFiles: null },
        { name: 'notcached', version: '1.0.0' },
        { name: 'weird', version: '1.0.0', licenceFiles: { LICENSE: GIBBERISH_TEXT } },
      ],
      npm: { app: [{ name: 'nofield', version: '1.0.0' }, { name: 'unlicensed', version: '1.0.0', license: 'UNLICENSED' }] },
    });
    const results = audit(tree);
    for (const name of ['nofile', 'notcached', 'weird', 'nofield']) assert.equal(byName(results, name).status, 'missing', name);
    assert.equal(byName(results, 'unlicensed').status, 'disallowed');
    assert.match(renderReport(results), /FAIL dart:weird 1\.0\.0 .*not recognised/);
    assert.match(renderReport(results), /FAIL npm:nofield 1\.0\.0 .*no licence/);
  });

  it('reads an npm licence from node_modules when the lockfile has none', () => {
    const tree = makeTree({ npm: { app: [{ name: 'only-in-modules', version: '1.0.0', nodeModulesLicense: 'MIT' }] } });
    assert.equal(byName(audit(tree), 'only-in-modules').status, 'approved');
  });

  it('handles a dual licence: one allowed side is enough, an AND needs both', () => {
    const tree = makeTree({
      npm: {
        app: [
          { name: 'dual', version: '1.0.0', license: 'MIT OR Apache-2.0' },
          { name: 'dual-one-side', version: '1.0.0', license: '(GPL-3.0-only OR MIT)' },
          { name: 'both-needed', version: '1.0.0', license: 'MIT AND GPL-3.0-only' },
          { name: 'neither', version: '1.0.0', license: 'GPL-2.0-only OR AGPL-3.0-only' },
        ],
      },
    });
    const results = audit(tree);
    assert.equal(byName(results, 'dual').status, 'approved');
    assert.equal(byName(results, 'dual-one-side').status, 'approved');
    assert.equal(byName(results, 'both-needed').status, 'disallowed');
    assert.equal(byName(results, 'neither').status, 'disallowed');
    assert.equal(evaluateSpdx('MIT OR', () => true), false, 'a truncated expression is not approved');
  });

  it('lets a named exception with a reason pass, only for the licence it names', () => {
    const tree = makeTree({
      dart: [{ name: 'special', version: '1.0.0', licenceFiles: { LICENSE: MPL_TEXT } }],
      npm: { app: [{ name: 'other', version: '1.0.0', license: 'MPL-2.0' }] },
    });
    const policy = `${POLICY}\nexception dart:special | MPL-2.0 | used unmodified as a library, owner approved 2026-12-26\n`;
    const results = audit(tree, policy);
    assert.equal(byName(results, 'special').status, 'exception');
    assert.match(renderReport(results), /EXCEPTION dart:special 1\.0\.0 .*MPL-2\.0: used unmodified/);
    assert.equal(byName(results, 'other').status, 'disallowed', 'an exception covers one package only');
    const changed = audit(tree, `${POLICY}\nexception dart:special | MIT | wrong licence\n`);
    assert.equal(byName(changed, 'special').status, 'disallowed', 'an exception does not cover a different licence');
    assert.match(byName(changed, 'special').message, /exception for dart:special covers MIT/);
  });

  it('reads Gradle licences from the POM in the Gradle cache, runtime apart from test', () => {
    const tree = makeTree({
      gradle: [
        { coordinate: 'androidx.work:work-runtime:2.0.0', pomLicence: 'The Apache Software License, Version 2.0' },
        { coordinate: 'com.example:sdk:1.0.0', pomLicence: 'Some Terms of Service' },
        { coordinate: 'junit:junit:4.13.2', config: 'testImplementation', pomLicence: 'Eclipse Public License 1.0' },
        { coordinate: 'com.example:nopom:1.0.0' },
      ],
    });
    const results = audit(tree);
    assert.equal(byName(results, 'androidx.work:work-runtime').status, 'approved');
    assert.equal(byName(results, 'com.example:sdk').status, 'disallowed');
    assert.equal(byName(results, 'junit:junit').scope, 'development');
    assert.equal(byName(results, 'junit:junit').licence, 'EPL-1.0');
    assert.equal(byName(results, 'com.example:nopom').status, 'missing');
  });

  it('reads vendored native code from its licence file; SDK packages need a declared licence', () => {
    const tree = makeTree({ vendored: [{ name: 'quickjs', text: MIT_TEXT }], dart: [{ name: 'flutter', version: '0.0.0', source: 'sdk' }] });
    const policy = `${POLICY}\nvendored quickjs | native/quickjs/LICENSE | engine\n`;
    assert.equal(byName(audit(tree, policy), 'quickjs').status, 'approved');
    assert.equal(byName(audit(tree, policy), 'flutter').status, 'missing');
    const declared = audit(tree, `${policy}\ndeclared dart:flutter | BSD-3-Clause | SDK licence file\n`);
    assert.equal(byName(declared, 'flutter').status, 'approved');
    const gone = audit(makeTree({}), `${POLICY}\nvendored quickjs | native/quickjs/LICENSE | engine\n`);
    assert.equal(byName(gone, 'quickjs').status, 'missing');
  });

  it('refuses a malformed or reasonless policy line', () => {
    assert.throws(() => parsePolicy('allow MIT\n'), /needs 2 non-empty fields/);
    assert.throws(() => parsePolicy('exception npm:x | MIT\n'), /needs 3/);
    assert.throws(() => parsePolicy('permit MIT | why\n'), /unknown entry kind/);
    assert.throws(() => parsePolicy('allow MIT | a\nallow mit | b\n'), /duplicate/);
  });

  it('is deterministic: two runs give the same report', () => {
    const tree = makeTree({ npm: { b: [{ name: 'z', version: '1.0.0', license: 'MIT' }, { name: 'a', version: '1.0.0', license: 'ISC' }] } });
    assert.equal(renderReport(audit(tree)), renderReport(audit(tree)));
  });
});

describe('licence-audit command', () => {
  const run = (tree, policyFile) =>
    spawnSync('node', [join(here, '../licence-audit.mjs'), '--root', tree.root, '--policy', policyFile, '--pub-cache', tree.pubCache, '--gradle-home', tree.gradleHome], { encoding: 'utf8' });

  it('exits 1 and names the package and licence for a disallowed dependency, 0 for a clean tree', () => {
    const policyFile = join(makeTree({}).root, 'policy.txt');
    writePolicy(policyFile);
    const bad = makeTree({ npm: { app: [{ name: 'gpl-thing', version: '9.9.9', license: 'GPL-3.0-only' }] } });
    const r = run(bad, policyFile);
    assert.equal(r.status, 1);
    assert.match(r.stdout, /FAIL npm:gpl-thing 9\.9\.9 .*GPL-3\.0-only/);
    const good = makeTree({ npm: { app: [{ name: 'fine', version: '1.0.0', license: 'MIT' }] } });
    assert.equal(run(good, policyFile).status, 0);
  });

  it('exits 2 when the policy file is malformed', () => {
    const policyFile = join(makeTree({}).root, 'policy.txt');
    writePolicy(policyFile, 'allow MIT\n');
    const r = run(makeTree({}), policyFile);
    assert.equal(r.status, 2);
    assert.match(r.stderr, /could not run/);
  });
});

function writePolicy(file, text = POLICY) {
  writeFileSync(file, text);
}
