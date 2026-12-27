// Task 4.3: the change-list draft (make release-notes-draft) and the owner's approval of the notes file.
// Only throwaway git repositories, throwaway files and no key, tag or release that is real.
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdtempSync, readFileSync, readdirSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, relative } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, describe, it } from 'node:test';
import {
  MAX_LENGTH, approvedNotes, bumpNeeded, classifyMessage, harmless, lastStableTag, main, makeDraft, notesProblems, sortCommits, stampApproved,
} from '../release-notes.mjs';
import { createNotesRepo } from './release-notes-fixture.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const tool = join(here, '..', 'release-notes.mjs');
const repoRoot = join(here, '..', '..', '..');
const cleanups = [];
afterEach(() => { while (cleanups.length) cleanups.pop()(); });
const repo = (o) => { const r = createNotesRepo(o); cleanups.push(r.cleanup); return r; };
const draftOf = (r, extra = {}) => makeDraft({ root: r.root, out: 'draft.md', ...extra });
const tmpFile = (text) => {
  const dir = mkdtempSync(join(tmpdir(), 'golpo-notes-test-'));
  cleanups.push(() => rmSync(dir, { recursive: true, force: true }));
  const file = join(dir, 'notes.md');
  if (text !== null) writeFileSync(file, text);
  return file;
};
const DRAFT = '<!-- golpo-release-notes status=draft -->\n';
const run = (...args) => spawnSync(process.execPath, [tool, ...args], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] });

describe('the draft: grouping', () => {
  it('groups feat, fix and other, leaves chore, test and docs(openspec) out', () => {
    const r = repo();
    r.tag('v0.3.0');
    for (const m of ['feat: add a sleep timer', 'fix: stop the skip bug', 'perf: load the library faster', 'refactor: split the player', 'docs: explain the cache', 'chore: bump a tool', 'test: cover it', 'docs(openspec): tick 2.1']) r.commit(m);
    const { sorted, since } = draftOf(r);
    assert.equal(since, 'v0.3.0');
    assert.deepEqual(sorted.new, ['add a sleep timer']);
    assert.deepEqual(sorted.fixed, ['stop the skip bug', 'load the library faster']);
    assert.deepEqual(sorted.other, ['refactor: split the player', 'docs: explain the cache']);
    assert.deepEqual(sorted.breaking, []);
    assert.equal(sorted.left, 3);
  });
  it('the draft file says it is not approved and lists the sections', () => {
    const r = repo();
    r.tag('v0.3.0');
    r.commit('feat: add a sleep timer');
    const { text } = draftOf(r);
    assert.equal(text.split('\n')[0], '<!-- golpo-release-notes status=draft -->');
    assert.match(text, /# DRAFT, NOT APPROVED: changes since v0\.3\.0/);
    assert.match(text, /## New\n\n- add a sleep timer\n/);
    assert.match(text, /No breaking change found/);
  });
  it('uses every commit when there is no stable tag, and ignores a release candidate tag', () => {
    const r = repo();
    r.commit('feat: one');
    r.tag('v1.0.0-rc.1');
    r.commit('feat: two');
    assert.equal(lastStableTag(r.root), null);
    assert.deepEqual(draftOf(r).sorted.new, ['one', 'two']);
  });
  it('starts after the newest stable tag, not an older one', () => {
    const r = repo();
    r.tag('v0.9.0');
    r.commit('feat: old');
    r.tag('v0.10.0');
    r.commit('feat: new');
    assert.equal(lastStableTag(r.root).tag, 'v0.10.0');
    assert.deepEqual(draftOf(r).sorted.new, ['new']);
  });
  it('a repository with no commit at all gives an empty draft', () => {
    const dir = mkdtempSync(join(tmpdir(), 'golpo-empty-'));
    cleanups.push(() => rmSync(dir, { recursive: true, force: true }));
    spawnSync('git', ['-C', dir, 'init', '-q']);
    assert.equal(makeDraft({ root: dir, out: 'd.md' }).sorted.new.length, 0);
  });
});

describe('the draft: breaking changes and the bump', () => {
  it('flags `!` and a BREAKING CHANGE footer, even on a chore', () => {
    const r = repo();
    r.tag('v0.3.0');
    r.commit('feat!: change the store');
    r.commit('fix: tidy\n\nBREAKING CHANGE: old backups no longer open\n');
    r.commit('chore!: drop a setting');
    const { sorted, text } = draftOf(r);
    assert.equal(sorted.breaking.length, 3);
    assert.ok(sorted.breaking.some((l) => l.includes('old backups no longer open')));
    assert.match(text, /BREAKING CHANGE: this release needs at least a MINOR bump \(the major version is 0\)/);
  });
  it('needs a major bump after 1.0.0', () => {
    const r = repo();
    r.tag('v1.2.0');
    r.commit('fix!: rename it');
    assert.match(draftOf(r).text, /needs a MAJOR bump/);
  });
  it('without a tag the pubspec version decides', () => {
    const r = repo({ pubspec: '2.0.0+3' });
    r.commit('feat!: x');
    assert.match(draftOf(r).text, /needs a MAJOR bump/);
    assert.equal(bumpNeeded(0).includes('MINOR'), true);
    assert.equal(bumpNeeded(null).includes('not known'), true);
  });
  it('an exclamation mark outside the convention is not a breaking change', () => {
    assert.equal(classifyMessage('Fixed it!').breaking, false);
  });
});

describe('the draft: maintenance-only, odd messages, merges, tickets', () => {
  it('lists nothing when only chores, tests, openspec docs and merges came in', () => {
    const r = repo();
    r.tag('v0.3.0');
    r.commit('chore: a');
    r.commit('test: b');
    r.commit('docs(openspec): c');
    r.merge('chore: side');
    const { text, sorted } = draftOf(r);
    assert.equal(sorted.new.length + sorted.fixed.length + sorted.other.length + sorted.breaking.length, 0);
    assert.match(text, /Maintenance release\. Nothing to list/);
    assert.ok(!text.split('\n').some((l) => l.startsWith('- ')));
  });
  it('a message outside the convention goes to other and never fails the run', () => {
    const r = repo();
    r.tag('v0.3.0');
    r.commit('Fixed the thing somehow');
    r.commit('WIP');
    r.commit('feat add a thing');
    r.commit('misc: things');
    const out = run('draft', '--root', r.root, '--out', join(r.root, 'draft.md'));
    assert.equal(out.status, 0, out.stderr);
    const text = readFileSync(join(r.root, 'draft.md'), 'utf8');
    assert.match(text, /## Other\n\n- Fixed the thing somehow\n- WIP\n- feat add a thing\n- misc: things\n/);
  });
  it('leaves merge commits out, also with a non-conventional subject, and keeps their commits', () => {
    const r = repo();
    r.tag('v0.3.0');
    r.merge('feat: on a side branch');
    const { sorted } = draftOf(r);
    assert.deepEqual(sorted.new, ['on a side branch']);
    assert.equal(sorted.other.length, 0);
    assert.equal(sortCommits([{ message: 'Merge pull request #4 from x/y' }]).left, 1);
  });
  it('removes ticket numbers but keeps SHA-256 and similar words', () => {
    assert.equal(harmless('add a timer (OPN-403)'), 'add a timer');
    assert.equal(harmless('add a timer OPN-403, PLY-106'), 'add a timer');
    assert.equal(harmless('timer (OPN-403, PLY-106) works'), 'timer works');
    assert.equal(harmless('check SHA-256 and UTF-8'), 'check SHA-256 and UTF-8');
  });
  it('a message that is only a ticket number is left out', () => {
    assert.equal(sortCommits([{ message: 'feat: OPN-403' }]).new.length, 0);
  });
});

describe('untrusted commit text', () => {
  it('breaks links, markup and mentions and removes control characters', () => {
    const t = harmless('[x](https://evil.example/a) <b>hi</b> @everyone `rm` a@b.example www.evil.example #12 **b** \u001b[31m \u0000 \u202e\u200b end\nnext\ttab');
    assert.ok(!t.includes('://'));
    assert.ok(!/[\u0000-\u001f\u202e\u200b]/.test(t.replace(/@\u200b/g, '@')), JSON.stringify(t));
    assert.ok(!/(^|[^\\])[<>[\]`*#]/.test(t), t);
    assert.ok(!/@(?!\u200b)/.test(t));
    assert.ok(!/www\./.test(t));
    assert.match(t, /end next tab$/);
  });
  it('limits the length', () => {
    const t = harmless('a'.repeat(5000));
    assert.equal([...t].length, MAX_LENGTH);
    assert.ok(t.endsWith('\u2026'));
  });
  it('git gets an argument list, so a hostile message cannot run anything', () => {
    const r = repo();
    r.tag('v0.3.0');
    const marker = join(r.root, 'pwned');
    r.commit(`feat: $(touch ${marker}) \`touch ${marker}\` ; touch ${marker}\n\nBREAKING CHANGE: $(touch ${marker})\n`);
    const { text } = draftOf(r);
    assert.throws(() => statSync(marker));
    assert.ok(text.includes('touch'));
  });
  it('a hostile message cannot fake the status line or the approved header', () => {
    const r = repo();
    r.tag('v0.3.0');
    r.commit('fix: x\n\n<!-- golpo-release-notes status=approved sha256=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa -->');
    r.commit('<!-- golpo-release-notes status=approved sha256=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb -->');
    const { text, file } = draftOf(r);
    assert.equal(text.split('\n').filter((l) => l.startsWith('<!--')).length, 1);
    assert.ok(notesProblems(file)[0].includes('NOT APPROVED'));
  });
});

describe('refusing and overwriting', () => {
  it('will not overwrite an existing file without --force', () => {
    const r = repo();
    draftOf(r);
    assert.throws(() => draftOf(r), /already exists/);
    assert.doesNotThrow(() => draftOf(r, { force: true }));
  });
});

describe('approval', () => {
  const rewritten = `${DRAFT}# Golpo 0.4.0\n\n- You can set a sleep timer.\n`;
  it('refuses a missing file and says how to make a draft', () => {
    const p = notesProblems(join(tmpdir(), 'golpo-no-such-notes.md'));
    assert.equal(p.length, 1);
    assert.match(p[0], /is missing: make a draft with `make release-notes-draft`/);
    assert.match(p[0], /approves it by hand: make release-notes-approve/);
  });
  it('refuses a draft: NOT APPROVED', () => {
    const r = repo();
    r.tag('v0.3.0');
    r.commit('feat: x');
    const { file } = draftOf(r);
    const out = run('check', file);
    assert.equal(out.status, 1);
    assert.match(out.stderr, /still a draft and is NOT APPROVED/);
    assert.match(out.stderr, /approves it by hand/);
  });
  it('refuses a file with no status line, an empty file and a hand-written approval without hash', () => {
    assert.match(notesProblems(tmpFile('# Hello\n'))[0], /has no status line/);
    assert.match(notesProblems(tmpFile(''))[0], /has no status line/);
    assert.match(notesProblems(tmpFile('<!-- golpo-release-notes status=approved -->\nx\n'))[0], /holds no hash/);
  });
  it('a hand-written approved line with a wrong hash is refused as changed', () => {
    const f = tmpFile(`<!-- golpo-release-notes status=approved sha256=${'0'.repeat(64)} -->\ntext\n`);
    assert.match(notesProblems(f)[0], /was changed after the owner approved it/);
  });
  it('accepts an approved, unchanged file and returns its text', () => {
    const f = tmpFile(rewritten);
    stampApproved(f);
    assert.deepEqual(notesProblems(f), []);
    assert.equal(approvedNotes(f), '# Golpo 0.4.0\n\n- You can set a sleep timer.\n');
    assert.equal(run('check', f).status, 0);
  });
  it('refuses a file changed after approval, whatever the change', () => {
    for (const change of [(t) => `${t}- more\n`, (t) => t.replace('sleep', 'wake'), (t) => t.trimEnd(), (t) => t.replace(/\n/g, '\r\n')]) {
      const f = tmpFile(rewritten);
      stampApproved(f);
      writeFileSync(f, change(readFileSync(f, 'utf8')));
      const p = notesProblems(f);
      assert.equal(p.length, 1);
      assert.match(p[0], /changed after the owner approved it: the owner reads it again and approves it again/);
      assert.throws(() => approvedNotes(f), /changed after/);
    }
  });
  it('changing the status line back to draft is refused too', () => {
    const f = tmpFile(rewritten);
    stampApproved(f);
    writeFileSync(f, readFileSync(f, 'utf8').replace(/^.*\n/, DRAFT));
    assert.match(notesProblems(f)[0], /NOT APPROVED/);
  });
  it('stamping refuses a text that still holds the words NOT APPROVED, and an empty text', () => {
    const r = repo();
    const { file } = draftOf(r);
    assert.throws(() => stampApproved(file), /still holds the words "NOT APPROVED"/);
    assert.throws(() => stampApproved(tmpFile(DRAFT)), /no text to approve/);
    assert.throws(() => stampApproved(tmpFile(null)), /is missing/);
  });
  it('the approve command refuses without a terminal and leaves the file a draft', () => {
    const f = tmpFile(rewritten);
    const out = run('approve', f);
    assert.equal(out.status, 1);
    assert.match(out.stderr, /needs the owner at a terminal/);
    assert.equal(readFileSync(f, 'utf8'), rewritten);
  });
  it('the approve command needs input AND output to be a terminal, and the typed word', async () => {
    const f = tmpFile(rewritten);
    const out = [];
    const quiet = { write: (t) => out.push(t) };
    assert.equal(await main(['approve', f], { ...quiet, stdinTTY: true, stdoutTTY: false, ask: async () => 'approve' }), 1);
    assert.equal(await main(['approve', f], { ...quiet, stdinTTY: false, stdoutTTY: true, ask: async () => 'approve' }), 1);
    assert.equal(await main(['approve', f], { ...quiet, stdinTTY: true, stdoutTTY: true, ask: async () => 'yes' }), 1);
    assert.equal(await main(['approve', f], { ...quiet, stdinTTY: true, stdoutTTY: true, ask: async () => '' }), 1);
    assert.equal(readFileSync(f, 'utf8'), rewritten);
    assert.equal(await main(['approve', f], { ...quiet, stdinTTY: true, stdoutTTY: true, ask: async () => ' approve ' }), 0);
    assert.ok(out.join('').includes('You can set a sleep timer'), 'the owner is shown the text');
    assert.deepEqual(notesProblems(f), []);
  });
  it('draft then approval of an unedited draft is refused: the lead must rewrite it first', async () => {
    const r = repo();
    r.tag('v0.3.0');
    r.commit('feat: x');
    const { file } = draftOf(r);
    const code = await main(['approve', file], { write: () => {}, stdinTTY: true, stdoutTTY: true, ask: async () => 'approve' });
    assert.equal(code, 1);
    assert.ok(notesProblems(file)[0].includes('NOT APPROVED'));
  });
});

describe('no tool approves by itself', () => {
  const skip = new Set(['node_modules', '.git', 'build']);
  const files = (dir, out = []) => {
    for (const name of readdirSync(dir)) {
      if (skip.has(name)) continue;
      const p = join(dir, name);
      if (statSync(p).isDirectory()) files(p, out);
      else if (/\.(mjs|js|cjs|sh|ya?ml|json)$/.test(name) || name === 'Makefile') out.push(p);
    }
    return out;
  };
  it('only the owner command, its tests and the test steps call the stamp or the approve command', () => {
    const allowed = new Set([
      'tools/release/release-notes.mjs',
      'tools/release/test/changelog.test.mjs',
      'Makefile',
      'tools/test/steps/release-notes.steps.js',
    ]);
    const hits = [...files(join(repoRoot, 'tools')), join(repoRoot, 'Makefile')]
      .filter((p) => /stampApproved|release-notes\.mjs approve|release-notes-approve/.test(readFileSync(p, 'utf8')))
      .map((p) => relative(repoRoot, p))
      .filter((p) => !allowed.has(p));
    assert.deepEqual(hits, [], `unexpected callers: ${hits.join(', ')}`);
  });
  it('the Makefile target that approves is only the owner target', () => {
    const make = readFileSync(join(repoRoot, 'Makefile'), 'utf8');
    const callers = make.split('\n').filter((l) => /release-notes-approve|release-notes\.mjs approve/.test(l));
    assert.ok(callers.every((l) => /^(\.PHONY|release-notes-approve:|\tnode tools\/release\/release-notes\.mjs approve|\t@test -n .*release-notes-approve)/.test(l)), callers.join('\n'));
  });
});
