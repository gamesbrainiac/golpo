// The guard for CODEOWNERS (bootstrap-foundation 7.7): every path in it matches a tracked file, unless the line says
// `[not yet]`; the required guardrail areas are all named; the owner is the repository owner's GitHub login.
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { describe, it } from 'node:test';
import { fileURLToPath } from 'node:url';
import { ownerOf, parseCodeowners, patternToRegExp, unmatched } from '../codeowners.mjs';

const root = join(dirname(fileURLToPath(import.meta.url)), '../../..');
const tracked = execFileSync('git', ['-C', root, 'ls-files', '--cached', '--others', '--exclude-standard'], { encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 }).split('\n').filter(Boolean);
const entries = parseCodeowners(readFileSync(join(root, 'CODEOWNERS'), 'utf8'));

describe('CODEOWNERS of this repository', () => {
  it('every path matches a tracked file, except the ones marked [not yet]', () => {
    const bad = unmatched(entries, tracked).map((e) => `line ${e.line}: ${e.pattern}`);
    assert.deepEqual(bad, [], `these CODEOWNERS paths match no file (mark a file that does not exist yet with "[not yet]"): ${bad.join(', ')}`);
  });

  it('names the guardrail areas', () => {
    const covered = (path) => ownerOf(entries, path) !== null;
    for (const p of [
      '.github/workflows/ci.yml', 'tools/ci/prepare.sh', 'tools/guardrails/no-dev-trust.mjs', 'tools/guardrails/no-docker.allow', 'analysis_options.yaml', 'app/analysis_options.yaml',
      'packages/golpo_core/analysis_options.yaml', 'tools/coverage/thresholds.json', 'tools/trace/trace.mjs', 'tools/audit/allowed-licences.txt', 'tools/check.sh',
      'tools/build-check/run.mjs', 'tools/release/guard/guard.mjs', 'tools/release/guard/markers.json', 'packages/plugin_sdk/src/manifest/allowlist.ts', 'packages/golpo_core/lib/src/plugins/domain_allowlist.dart', 'lefthook.yml', '.gitleaks.toml', 'tools/hooks/install.sh', 'CODEOWNERS',
      'tools/hooks/keystore-scan.mjs', 'tools/release/sign-apk.sh', 'tools/release/sign-apk.mjs', 'tools/release/signing-fingerprint.txt', 'tools/release/android-open-check.mjs',
    ]) assert.ok(covered(p), `${p} is not covered`);
  });

  it('every entry has an owner (the login of the repository remote) and says what it protects', () => {
    for (const e of entries) {
      assert.deepEqual(e.owners, ['@gamesbrainiac'], `line ${e.line}`);
      assert.ok(e.what.length > 5, `line ${e.line} needs a "# what it protects" comment`);
    }
  });

  it('says that nothing is enforced by it', () => {
    assert.match(readFileSync(join(root, 'CODEOWNERS'), 'utf8'), /NOTHING IS ENFORCED BY THIS FILE/);
  });

  it('a [not yet] path is explained and the guard fails once a normal path is missing', () => {
    const fake = parseCodeowners('/gone.txt @o  # what it was\n/later.txt @o  # [not yet] what it will be\n');
    assert.deepEqual(unmatched(fake, ['a.txt']).map((e) => e.pattern), ['/gone.txt']);
    assert.equal(fake[1].what, 'what it will be');
  });
});

describe('pattern matching', () => {
  const m = (pattern, path) => patternToRegExp(pattern).test(path);
  it('anchors, folders, wildcards', () => {
    assert.ok(m('/a/b.txt', 'a/b.txt') && !m('/a/b.txt', 'x/a/b.txt'));
    assert.ok(m('/dir/', 'dir/x/y.txt') && m('/dir/**', 'dir/x/y.txt') && !m('/dir/', 'dirx/y.txt'));
    assert.ok(m('/packages/*/f.yaml', 'packages/core/f.yaml') && !m('/packages/*/f.yaml', 'packages/a/b/f.yaml'));
    assert.ok(m('f.yaml', 'deep/er/f.yaml') && m('/tools/trace/*.mjs', 'tools/trace/t.mjs') && !m('/tools/trace/*.mjs', 'tools/trace/test/t.mjs'));
  });
  it('the last matching line wins', () => {
    const e = parseCodeowners('/a/ @x  # first\n/a/b.txt @y  # second\n');
    assert.equal(ownerOf(e, 'a/b.txt').what, 'second');
    assert.equal(ownerOf(e, 'a/c.txt').what, 'first');
    assert.equal(ownerOf(e, 'z'), null);
  });
});
