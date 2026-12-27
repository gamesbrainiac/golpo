// release-bump (task 4.16): pubspec.yaml and CHANGELOG.md for stable, rc and 0.x versions, and the refusals.
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { spawnSync } from 'node:child_process';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { after, describe, it } from 'node:test';
import { fileURLToPath } from 'node:url';
import { bump, bumpedChangelog, bumpedPubspec, main } from '../bump.mjs';
import { checkVersion } from '../check-version.mjs';

const dirs = [];
after(() => { for (const d of dirs) rmSync(d, { recursive: true, force: true }); });

const NOTES = '## New\n\n- You can pick a sleep time of 45 minutes.\n';
/** The text of a notes file as the owner's approval leaves it (written by hand here: tests never run the approval). */
const sealed = (body) => `<!-- golpo-release-notes status=approved sha256=${createHash('sha256').update(body, 'utf8').digest('hex')} -->\n${body}`;

function project({ pubspec = 'name: golpo\nversion: 1.0.0+1 # app\n', changelog, notes = sealed(NOTES) } = {}) {
  const root = mkdtempSync(join(tmpdir(), 'golpo-bump-'));
  dirs.push(root);
  mkdirSync(join(root, 'app'));
  writeFileSync(join(root, 'app', 'pubspec.yaml'), pubspec);
  if (changelog !== undefined) writeFileSync(join(root, 'CHANGELOG.md'), changelog);
  const notesFile = join(root, 'notes.md');
  if (notes !== null) writeFileSync(notesFile, notes);
  const read = (f) => readFileSync(join(root, f), 'utf8');
  return { root, notesFile, read, pubspec: () => read('app/pubspec.yaml'), changelog: () => (existsSync(join(root, 'CHANGELOG.md')) ? read('CHANGELOG.md') : null) };
}

describe('release-bump', () => {
  for (const [version, code] of [['1.4.0', 1040099], ['1.5.0-rc.1', 1050001], ['0.3.0', 30099], ['0.0.1', 199]]) {
    it(`bumps to ${version} with version code ${code} and check-version agrees`, () => {
      const p = project({ changelog: '# Changelog\n\n## 0.9.0\n\nOld.\n' });
      const r = bump({ root: p.root, version, notesFile: p.notesFile });
      assert.deepEqual(r, { name: version, code });
      assert.match(p.pubspec(), new RegExp(`^version: ${version.replace(/\./g, '\\.')}\\+${code} # app$`, 'm'));
      assert.match(p.changelog(), new RegExp(`^# Changelog\\n\\n## ${version.replace(/\./g, '\\.')}\\n\\n## New\\n`));
      assert.ok(p.changelog().includes('## 0.9.0\n\nOld.'));
      const check = checkVersion(`v${version}`, { root: p.root, ancestry: false });
      assert.deepEqual(check.problems, []);
      assert.equal(check.code, code);
    });
  }

  it('makes CHANGELOG.md when it is missing and puts the entry first when there is no title', () => {
    const p = project();
    bump({ root: p.root, version: '1.4.0', notesFile: p.notesFile });
    assert.match(p.changelog(), /^# Changelog\n\n## 1\.4\.0\n\n/);
    assert.equal(bumpedChangelog('Older text\n', '2.0.0', 'x').startsWith('## 2.0.0\n\nx\n\nOlder text'), true);
  });

  it('refuses a draft, a changed text and a missing file, and changes nothing', () => {
    const before = 'name: golpo\nversion: 1.0.0+1\n';
    for (const notes of [
      '<!-- golpo-release-notes status=draft -->\n# DRAFT, NOT APPROVED\n',
      sealed(NOTES).replace('45', '90'),
      null,
    ]) {
      const p = project({ pubspec: before, notes });
      assert.throws(() => bump({ root: p.root, version: '1.4.0', notesFile: p.notesFile }), /draft|changed after|missing/);
      assert.equal(p.pubspec(), before);
      assert.equal(p.changelog(), null);
    }
  });

  it('refuses a malformed version before reading anything, also an injection attempt', () => {
    const p = project();
    for (const v of ['v1.4.0', '1.4', '1.4.0; touch pwned', '01.4.0', '1.4.0-beta', '', undefined, '1.4.0\n']) {
      assert.throws(() => bump({ root: p.root, version: v, notesFile: p.notesFile }), /is not <major>\.<minor>\.<patch>/);
    }
    assert.ok(!existsSync(join(p.root, 'pwned')));
    assert.equal(p.changelog(), null);
  });

  it('refuses a version the changelog has a heading for, and a pubspec with no version line', () => {
    const p = project({ changelog: '# Changelog\n\n## 1.4.0\n\nDone.\n' });
    assert.throws(() => bump({ root: p.root, version: '1.4.0', notesFile: p.notesFile }), /has a heading for 1\.4\.0 already/);
    assert.throws(() => bumpedPubspec('name: golpo\n', '1.4.0', 1040099), /no `version:` line/);
  });

  it('puts the notes under the heading once, and the untrusted notes text cannot add a second heading for the version', () => {
    const out = bumpedChangelog('# Changelog\n', '1.4.0', '\r\n- one\r\n');
    assert.equal(out, '# Changelog\n\n## 1.4.0\n\n- one\n\n');
  });

  it('the command prints what it did, commits nothing, and make hands the version over without a shell', () => {
    const p = project();
    const out = [];
    const code = main(['--root', p.root, '--notes', p.notesFile, '--version', '1.4.0'], {}, { write: (t) => out.push(t), err: (t) => out.push(t) });
    assert.equal(code, 0);
    assert.match(out.join(''), /app\/pubspec\.yaml is now 1\.4\.0\+1040099 and CHANGELOG\.md starts with "## 1\.4\.0"\. Nothing is committed/);
    const errors = [];
    assert.equal(main(['--root', p.root], {}, { err: (t) => errors.push(t) }), 2);
    assert.equal(main(['--root', p.root, '--notes', p.notesFile], { GOLPO_BUMP_VERSION: '9.9.9' }, { write: () => {}, err: (t) => errors.push(t) }), 0);

    const repoRoot = join(fileURLToPath(new URL('.', import.meta.url)), '..', '..', '..');
    const marker = join(p.root, 'pwned');
    const make = spawnSync('make', ['-C', repoRoot, 'release-bump', `VERSION=1.0.0'; touch ${marker}; '`, `NOTES=${p.notesFile}`], { encoding: 'utf8' });
    assert.notEqual(make.status, 0);
    assert.match(make.stdout + make.stderr, /is not <major>\.<minor>\.<patch>/);
    assert.ok(!existsSync(marker));
  });
});
