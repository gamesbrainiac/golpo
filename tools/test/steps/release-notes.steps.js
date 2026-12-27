import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { spawnSync } from 'node:child_process';
import assert from 'node:assert/strict';
import { After, Given, Then, When } from '@cucumber/cucumber';
import { stampApproved } from '../../release/release-notes.mjs';
import { createNotesRepo } from '../../release/test/release-notes-fixture.mjs';

// Real steps (OPN-403) of the "Release notes drafted from commits and approved by the owner" scenarios: the real
// tools/release/release-notes.mjs on throwaway git repositories and throwaway files. No tag, release or key is real.

const tool = join(import.meta.dirname, '..', '..', 'release', 'release-notes.mjs');
const cli = (args) => {
  const r = spawnSync(process.execPath, [tool, ...args], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] });
  return { code: r.status, out: r.stdout, err: r.stderr };
};
const DRAFT_LINE = '<!-- golpo-release-notes status=draft -->';
const section = (text, title) => {
  const lines = text.split('\n');
  const at = lines.indexOf(`## ${title}`);
  assert.notEqual(at, -1, `no section "${title}" in the draft:\n${text}`);
  const rest = lines.slice(at + 1);
  const end = rest.findIndex((l) => l.startsWith('## '));
  return (end < 0 ? rest : rest.slice(0, end)).join('\n');
};

Given('a release repository whose last stable release tag is {string}', function (tag) {
  this.notesRepo = createNotesRepo();
  this.notesRepo.tag(tag);
});
Given('a commit {string}', function (message) {
  this.notesRepo.commit(message.replace(/\\u001b/g, '\u001b'));
});
Given('a commit with a footer {string}', function (footer) {
  this.notesRepo.commit(`fix: tidy the backup reader\n\n${footer}\n`);
});
Given('a merge commit', function () {
  this.notesRepo.merge('chore: work on a side branch');
});
When('the change-list draft is made', function () {
  this.draftFile = join(this.notesRepo.root, 'draft.md');
  this.last = cli(['draft', '--root', this.notesRepo.root, '--out', this.draftFile]);
  this.draftText = this.last.code === 0 ? readFileSync(this.draftFile, 'utf8') : '';
});
Then('the run succeeds', function () {
  assert.equal(this.last.code, 0, this.last.err);
});
Then('the draft lists {string} under {string}', function (text, title) {
  assert.ok(section(this.draftText, title).includes(text), `"${text}" not under "${title}":\n${this.draftText}`);
});
Then('the draft does not mention {string}', function (text) {
  assert.ok(!this.draftText.includes(text), `the draft mentions "${text}":\n${this.draftText}`);
});
Then('the draft is marked as not approved', function () {
  assert.equal(this.draftText.split('\n')[0], DRAFT_LINE);
  assert.ok(this.draftText.includes('NOT APPROVED'));
});
Then('the draft names the version bump it needs', function () {
  assert.match(this.draftText, /BREAKING CHANGE: this release needs .*bump/);
});
Then('the draft says the release needs {string}', function (text) {
  assert.ok(this.draftText.includes(`this release needs ${text}`), this.draftText);
});
Then('the draft lists no change', function () {
  assert.equal(this.draftText.split('\n').filter((l) => l.startsWith('- ')).length, 0, this.draftText);
});
Then('the draft says it is a maintenance release', function () {
  assert.ok(this.draftText.includes('Maintenance release'), this.draftText);
});
Then('the draft holds no link, no markup and no working mention', function () {
  const items = this.draftText.split('\n').filter((l) => l.startsWith('- ')).join('\n');
  assert.ok(items.length > 0, 'the commit was not listed');
  assert.ok(!items.includes('://'), items);
  assert.ok(!/(^|[^\\])[<>[\]]/.test(items.replace(/^- /gm, '')), `unescaped markup:\n${items}`);
  assert.ok(!/@(?!\u200b)/.test(items), `a working mention:\n${items}`);
});
Then('the draft holds no control character', function () {
  assert.ok(!/[\u0000-\u0009\u000b-\u001f\u007f-\u009f]/.test(this.draftText), 'a control character is in the draft');
});

// ---- the approval

const notesDir = (world) => {
  world.notesDir ??= mkdtempSync(join(tmpdir(), 'golpo-notes-file-'));
  return world.notesDir;
};
const body = '# Golpo 0.4.0\n\n- You can set a sleep timer.\n';
Given('a draft notes file', function () {
  this.notesFile = join(notesDir(this), 'notes.md');
  writeFileSync(this.notesFile, `${DRAFT_LINE}\n# DRAFT, NOT APPROVED: changes since v0.3.0\n\n- add a sleep timer\n`);
});
Given('a draft notes file whose text was rewritten', function () {
  this.notesFile = join(notesDir(this), 'notes.md');
  writeFileSync(this.notesFile, `${DRAFT_LINE}\n${body}`);
});
Given('an approved notes file', function () {
  this.notesFile = join(notesDir(this), 'notes.md');
  writeFileSync(this.notesFile, `${DRAFT_LINE}\n${body}`);
  stampApproved(this.notesFile); // a test of the check, standing in for the owner's hand
});
Given('no notes file', function () {
  this.notesFile = join(notesDir(this), 'no-such-notes.md');
});
When('the notes file is edited', function () {
  writeFileSync(this.notesFile, `${readFileSync(this.notesFile, 'utf8')}- And it is free.\n`);
});
When('the notes file is checked', function () {
  this.last = cli(['check', this.notesFile]);
});
When('the approval command runs without a terminal', function () {
  this.last = cli(['approve', this.notesFile]);
});
Then('the check is refused saying the file is {string}', function (text) {
  assert.notEqual(this.last.code, 0);
  assert.ok(this.last.err.includes(text), this.last.err);
});
Then('the check is refused saying the file {string}', function (text) {
  assert.notEqual(this.last.code, 0);
  assert.ok(this.last.err.includes(text), this.last.err);
});
Then('the refusal says the owner approves it by hand', function () {
  assert.ok(this.last.err.includes('approves it by hand'), this.last.err);
});
Then('the refusal says to make a draft with {string}', function (text) {
  assert.ok(this.last.err.includes(text), this.last.err);
});
Then('the approval is refused and the notes file is still a draft', function () {
  assert.notEqual(this.last.code, 0);
  assert.equal(readFileSync(this.notesFile, 'utf8').split('\n')[0], DRAFT_LINE);
});

After(function () {
  this.notesRepo?.cleanup();
  if (this.notesDir) rmSync(this.notesDir, { recursive: true, force: true });
});
