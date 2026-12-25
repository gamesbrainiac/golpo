import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdirSync, mkdtempSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, it } from 'node:test';
import { checkVersion, hasChangelogHeading, pubspecVersion } from '../check-version.mjs';

const script = join(dirname(fileURLToPath(import.meta.url)), '..', 'check-version.mjs');
const git = (cwd, ...args) => {
  const r = spawnSync('git', ['-C', cwd, '-c', 'user.name=t', '-c', 'user.email=t@example.com', '-c', 'commit.gpgsign=false', ...args], { encoding: 'utf8' });
  assert.equal(r.status, 0, r.stderr);
  return r.stdout.trim();
};
// A fixture repository: main holds one commit with pubspec and changelog.
const fixture = ({ pubspec = '1.4.0+7', changelog = '# Changelog\n\n## [1.4.0] - 2026-01-01\n\n- x\n' } = {}) => {
  const root = mkdtempSync(join(tmpdir(), 'golpo-check-version-'));
  git(root, 'init', '-q', '-b', 'main');
  mkdirSync(join(root, 'app'));
  writeFileSync(join(root, 'app', 'pubspec.yaml'), `name: golpo\nversion: ${pubspec}\nenvironment:\n  sdk: ^3.0.0\n`);
  if (changelog !== null) writeFileSync(join(root, 'CHANGELOG.md'), changelog);
  git(root, 'add', '.');
  git(root, 'commit', '-q', '-m', 'init');
  return root;
};
const opts = (root, extra = {}) => ({ root, defaultBranch: 'main', ...extra });
const ledger = (names) => {
  const dir = mkdtempSync(join(tmpdir(), 'golpo-ledger-'));
  for (const n of names) mkdirSync(join(dir, n, 'x'), { recursive: true });
  return dir;
};
const cli = (...args) => {
  const r = spawnSync(process.execPath, [script, ...args], { encoding: 'utf8' });
  return { code: r.status, out: r.stdout, err: r.stderr };
};

describe('pass cases', () => {
  it('stable tag agrees everywhere', () => {
    const r = checkVersion('v1.4.0', opts(fixture()));
    assert.deepEqual(r.problems, []);
    assert.equal(r.ok, true);
    assert.deepEqual([r.name, r.code], ['1.4.0', 1_040_099]);
  });
  it('release candidate tag', () => {
    const root = fixture({ pubspec: '1.5.0-rc.1+1', changelog: '## 1.5.0-rc.1\n' });
    const r = checkVersion('v1.5.0-rc.1', opts(root));
    assert.deepEqual(r.problems, []);
    assert.equal(r.code, 1_050_001);
  });
  it('0.x version, quoted pubspec version, v-prefixed heading', () => {
    const root = fixture({ pubspec: '"0.1.0"', changelog: '## v0.1.0\n' });
    assert.deepEqual(checkVersion('v0.1.0', opts(root)).problems, []);
  });
  it('code above the ledger passes', () => {
    assert.deepEqual(checkVersion('v1.4.0', opts(fixture(), { ledgerDir: ledger(['1.3.0', '1.4.0-rc.2']) })).problems, []);
  });
  it('an existing tag on main passes', () => {
    const root = fixture();
    git(root, 'tag', 'v1.4.0');
    git(root, 'commit', '-q', '--allow-empty', '-m', 'later');
    assert.deepEqual(checkVersion('v1.4.0', opts(root)).problems, []);
  });
});

describe('tag format', () => {
  for (const tag of ['release-1.4', '1.4.0', 'v1.4', 'v1.4.0-beta.1', 'v01.4.0', 'v1.4.0 ', 'v1.4.0-rc.0', 'v1.4.100', '']) {
    it(`rejects ${JSON.stringify(tag)}`, () => {
      const r = checkVersion(tag, opts(fixture()));
      assert.equal(r.ok, false);
      assert.equal(r.problems.length, 1);
    });
  }
});

describe('mismatches', () => {
  it('pubspec disagrees: the message names both values', () => {
    const r = checkVersion('v1.4.0', opts(fixture({ pubspec: '1.3.9+1' })));
    assert.deepEqual(r.problems, ['tag v1.4.0 says 1.4.0 but pubspec.yaml says 1.3.9']);
  });
  it('pubspec has no version line', () => {
    const root = fixture();
    writeFileSync(join(root, 'app', 'pubspec.yaml'), 'name: golpo\n');
    assert.match(checkVersion('v1.4.0', opts(root)).problems[0], /has no `version:` line/);
  });
  it('pubspec missing', () => {
    assert.match(checkVersion('v1.4.0', opts(fixture(), { pubspec: '/nonexistent/pubspec.yaml' })).problems[0], /does not exist/);
  });
  it('changelog heading for another version', () => {
    const r = checkVersion('v1.4.0', opts(fixture({ changelog: '## [1.3.0] - 2025-12-01\n' })));
    assert.match(r.problems.join('\n'), /has no heading "## 1\.4\.0"/);
  });
  it('a version only mentioned in the text, or at another level, is not a heading', () => {
    const r = checkVersion('v1.4.0', opts(fixture({ changelog: '# 1.4.0\n\nsee 1.4.0\n### 1.4.0\n## 1.4.01\n## 1.4.0-rc.1\n' })));
    assert.equal(r.ok, false);
  });
  it('changelog missing', () => {
    const r = checkVersion('v1.4.0', opts(fixture({ changelog: null })));
    assert.match(r.problems[0], /CHANGELOG\.md does not exist/);
  });
  it('rc tag against a stable pubspec', () => {
    const r = checkVersion('v1.4.0-rc.1', opts(fixture()));
    assert.match(r.problems.join('\n'), /says 1\.4\.0-rc\.1 but pubspec\.yaml says 1\.4\.0/);
  });
  it('reports every mismatch, one message each', () => {
    const r = checkVersion('v1.4.0', opts(fixture({ pubspec: '1.3.9', changelog: '## 1.3.9\n' })));
    assert.equal(r.problems.length, 2);
  });
  it('code not above the ledger (withdrawn version stays in it)', () => {
    const r = checkVersion('v1.4.0', opts(fixture(), { ledgerDir: ledger(['1.4.0']) }));
    assert.match(r.problems[0], /not greater than the highest released code 1040099/);
  });
});

describe('default-branch ancestry', () => {
  it('a commit only on a side branch fails', () => {
    const root = fixture();
    git(root, 'checkout', '-q', '-b', 'side');
    git(root, 'commit', '-q', '--allow-empty', '-m', 'side work');
    git(root, 'tag', 'v1.4.0');
    const r = checkVersion('v1.4.0', opts(root));
    assert.match(r.problems.join('\n'), /not on the default branch main/);
  });
  it('--commit selects the commit when the tag does not exist yet', () => {
    const root = fixture();
    const first = git(root, 'rev-parse', 'HEAD');
    git(root, 'checkout', '-q', '-b', 'side');
    git(root, 'commit', '-q', '--allow-empty', '-m', 'side work');
    assert.deepEqual(checkVersion('v1.4.0', opts(root, { commit: first })).problems, []);
    assert.equal(checkVersion('v1.4.0', opts(root, { commit: 'HEAD' })).ok, false);
  });
  it('an unknown default branch is a problem, not a pass', () => {
    assert.match(checkVersion('v1.4.0', opts(fixture(), { defaultBranch: 'nope' })).problems[0], /cannot be resolved/);
  });
  it('can be switched off', () => {
    assert.deepEqual(checkVersion('v1.4.0', opts(fixture(), { defaultBranch: 'nope', ancestry: false })).problems, []);
  });
});

describe('helpers', () => {
  it('pubspecVersion', () => {
    assert.equal(pubspecVersion('version: 1.2.3+4\n'), '1.2.3');
    assert.equal(pubspecVersion('version: 1.2.3-rc.1 # c\n'), '1.2.3-rc.1');
    assert.equal(pubspecVersion('name: x\n  version: 1.0.0\n'), null);
  });
  it('hasChangelogHeading', () => {
    assert.equal(hasChangelogHeading('## [1.4.0] - 2026-01-01', '1.4.0'), true);
    assert.equal(hasChangelogHeading('## 1.4.0', '1.4.0'), true);
    assert.equal(hasChangelogHeading('## 1x4x0', '1.4.0'), false);
  });
});

describe('CLI', () => {
  it('exits 0 and prints the version', () => {
    const r = cli('v1.4.0', '--root', fixture(), '--default-branch', 'main');
    assert.equal(r.code, 0, r.err);
    assert.match(r.out, /version check ok: 1\.4\.0 1040099/);
  });
  it('exits 1 with one line per problem', () => {
    const r = cli('v1.4.0', '--root', fixture({ pubspec: '1.3.9', changelog: '## 1.3.9\n' }), '--default-branch', 'main');
    assert.equal(r.code, 1);
    assert.equal(r.err.trim().split('\n').length, 2);
    assert.match(r.err, /^check-version: tag v1\.4\.0 says 1\.4\.0 but pubspec\.yaml says 1\.3\.9/);
  });
  it('exits 2 on bad usage', () => {
    assert.equal(cli().code, 2);
    assert.equal(cli('v1.4.0', '--bogus').code, 2);
    assert.equal(cli('v1.4.0', '--root').code, 2);
  });
});
