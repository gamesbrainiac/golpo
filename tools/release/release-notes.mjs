// The change list of a release (add-open-distribution task 4.3; owner decision of 2026-12-27).
//
// A COMMAND DRAFTS the list, THE LEAD REWRITES it in plain language, THE OWNER READS, CORRECTS AND APPROVES it by hand.
// Nothing here publishes anything and nothing approves by itself.
//
//   node release-notes.mjs draft   [--out FILE] [--force] [--root REPO]   (make release-notes-draft)
//   node release-notes.mjs check   FILE                                    (make release-notes-check; release-prepare calls it)
//   node release-notes.mjs approve FILE                                    (make release-notes-approve; the owner, at a terminal)
//
// draft   Reads `git log` since the last stable release tag (v<major>.<minor>.<patch>, no -rc; everything when there is
//         none) and sorts the commits into breaking, new, fixed and other. A message outside the Conventional Commit
//         convention goes to "other" and never fails the run. Left out: merge commits, `chore`, `test`, `docs(openspec)`
//         and ticket numbers in the text. A breaking change (`!` or a `BREAKING CHANGE:` footer) is flagged with the version
//         bump it needs (minor while the major version is 0, else major). The file starts with a status line that says
//         `status=draft`. It refuses to overwrite an existing file unless --force (the lead's rewrite is not lost).
// check   Exit 0 only for a file whose first line says `status=approved sha256=<hash>` and whose text after that line
//         still has that hash. A missing file, a draft and a changed file each get a message that says what to do.
// approve Needs a terminal for input AND output and the owner typing `approve` after the text was printed; it then
//         replaces the first line. The hash is the only seal (no key): it shows a change after approval, not who made it.
//
// COMMIT MESSAGES ARE UNTRUSTED TEXT (they end on a public page): git is run with an argument list (no shell), control
// and invisible characters are removed, the length is limited, Markdown is escaped, links and `@mentions` are broken.
import { spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { existsSync, mkdirSync, readFileSync, statSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { createInterface } from 'node:readline';
import { fileURLToPath } from 'node:url';
import { pubspecVersion } from './check-version.mjs';

const here = dirname(fileURLToPath(import.meta.url));

export class NotesError extends Error {}

export const DEFAULT_DRAFT = 'build/release/notes-draft.md';
export const MAX_LENGTH = 200;
const STABLE_TAG = /^v(\d+)\.(\d+)\.(\d+)$/;
const HEADER = /^<!-- golpo-release-notes status=(draft|approved)(?: sha256=([0-9a-f]{64}))? -->$/;
const DRAFT_HEADER = '<!-- golpo-release-notes status=draft -->';
const DRAFT_MARK = /NOT APPROVED/;

const sha256 = (text) => createHash('sha256').update(text, 'utf8').digest('hex');

// ------------------------------------------------------------------------------------------------ untrusted text

// Not tickets although they look like one.
const NOT_TICKET = new Set(['SHA', 'AES', 'RSA', 'UTF', 'ISO', 'TLS', 'SSL', 'MD', 'DES', 'RFC', 'EC', 'ES']);
const TICKET = /\b([A-Z]{2,6})-\d{1,5}\b/g;
/** The ticket numbers in a text. */
export const ticketsIn = (text) => [...text.matchAll(TICKET)].filter((m) => !NOT_TICKET.has(m[1])).map((m) => m[0]);

/**
 * One commit message line as plain text for a public page: control characters (tabs and newlines become a space) and
 * invisible or direction-changing characters are removed, ticket numbers are dropped, the length is limited, Markdown
 * is escaped, a link or an e-mail address is broken up and an `@mention` gets an invisible mark so it mentions nobody.
 */
export function harmless(text, max = MAX_LENGTH) {
  let t = String(text)
    .replace(/[\u0000-\u001f\u007f-\u009f\u2028\u2029]/g, ' ')
    .replace(/[\u00ad\u061c\u115f\u1160\u17b4\u17b5\u180e\u200b-\u200f\u202a-\u202e\u2060-\u206f\u3164\ufeff\ufff9-\ufffb]/g, '');
  t = t.replace(TICKET, (all, prefix) => (NOT_TICKET.has(prefix) ? all : '\u0001'));
  t = t.replace(/[ \t]*\(\s*(?:\u0001[\s,;]*)+\)/g, '').replace(/[ \t]*(?:\u0001[\s,;]*)+/g, ' ');
  t = t.replace(/\s+/g, ' ').replace(/\s+([,;.])/g, '$1').replace(/^[\s,;]+|[\s,;]+$/g, '');
  const chars = [...t];
  if (chars.length > max) t = `${chars.slice(0, max - 1).join('').trimEnd()}\u2026`;
  t = t
    .replace(/[\\`*_[\]<>#|~!&{}$]/g, (c) => `\\${c}`)
    .replace(/:\/\//g, '\\:\\/\\/')
    .replace(/\bwww\./gi, (m) => `${m.slice(0, 3)}\\.`)
    .replace(/@/g, '@\u200b');
  return t;
}

// ------------------------------------------------------------------------------------------------ commits

/** Reads one message: { type, scope, breaking, text, conventional, left, footer }. */
export function classifyMessage(message) {
  const lines = String(message).replace(/\r\n?/g, '\n').split('\n');
  const subject = (lines[0] ?? '').trim();
  const footer = lines.slice(1).map((l) => /^BREAKING[ -]CHANGE:[ \t]*(.*)$/.exec(l)).find(Boolean)?.[1] ?? null;
  const m = /^([A-Za-z]+)(?:\(([^()\s][^()]*)\))?(!)?:[ \t]+(\S.*)$/.exec(subject);
  if (!m) return { type: null, scope: null, breaking: footer !== null, text: subject, conventional: false, left: false, footer, subject };
  const type = m[1].toLowerCase();
  const scope = m[2] ?? null;
  const left = type === 'chore' || type === 'test' || (type === 'docs' && scope !== null && /^openspec\b/i.test(scope));
  return { type, scope, breaking: m[3] === '!' || footer !== null, text: m[4].trim(), conventional: true, left, footer, subject };
}

/** The sections of a list of { message }: { breaking, new, fixed, other } of plain-text lines, plus `left` (count). */
export function sortCommits(commits) {
  const out = { breaking: [], new: [], fixed: [], other: [], left: 0 };
  for (const { message } of commits) {
    const c = classifyMessage(message);
    if (/^Merge /.test(c.subject) && !c.conventional) { out.left += 1; continue; }
    if (c.left && !c.breaking) { out.left += 1; continue; }
    const section = c.breaking ? 'breaking' : c.type === 'feat' ? 'new' : c.type === 'fix' || c.type === 'perf' ? 'fixed' : 'other';
    const shown = !c.conventional ? c.text : section === 'other' ? `${c.type}${c.scope ? `(${c.scope})` : ''}: ${c.text}` : c.scope ? `${c.scope}: ${c.text}` : c.text;
    let line = harmless(shown);
    if (c.footer) line += ` Breaking: ${harmless(c.footer)}`;
    if (!line.trim() || !harmless(c.text).trim()) { out.left += 1; continue; }
    out[section].push(line);
  }
  return out;
}

function git(root, args) {
  const r = spawnSync('git', ['-C', root, '-c', 'core.quotepath=off', ...args], { encoding: 'utf8', maxBuffer: 512 * 1024 * 1024 });
  if (r.status !== 0) throw new NotesError(`git ${args[0]} failed: ${(r.stderr || r.error?.message || '').trim()}`);
  return r.stdout;
}

/** The newest stable release tag (v1.2.3, never -rc) reachable from HEAD: { tag, major, minor, patch } or null. */
export function lastStableTag(root) {
  if (spawnSync('git', ['-C', root, 'rev-parse', '--verify', '-q', 'HEAD'], { encoding: 'utf8' }).status !== 0) return null;
  const tags = git(root, ['tag', '--list', '--merged', 'HEAD']).split('\n')
    .map((t) => [t.trim(), STABLE_TAG.exec(t.trim())]).filter(([, m]) => m)
    .map(([tag, m]) => ({ tag, major: +m[1], minor: +m[2], patch: +m[3] }));
  tags.sort((a, b) => b.major - a.major || b.minor - a.minor || b.patch - a.patch);
  return tags[0] ?? null;
}

/** Commit messages since the tag (all when null), oldest first, merge commits excluded: [{ hash, message }]. */
export function commitsSince(root, tag) {
  const range = tag ? [`${tag}..HEAD`] : ['HEAD'];
  if (!tag && spawnSync('git', ['-C', root, 'rev-parse', '--verify', '-q', 'HEAD'], { encoding: 'utf8' }).status !== 0) return [];
  const parts = git(root, ['log', '--no-merges', '--reverse', '-z', '--format=%H%x00%B', ...range]).split('\0');
  const commits = [];
  for (let i = 0; i + 1 < parts.length; i += 2) commits.push({ hash: parts[i], message: parts[i + 1] });
  return commits;
}

/** What a breaking change needs: minor while the major version is 0, else major. `major` null: not known. */
export function bumpNeeded(major) {
  if (major === null) return 'a minor bump while the major version is 0, else a major bump (the current version is not known: check it)';
  return major === 0 ? 'at least a MINOR bump (the major version is 0)' : 'a MAJOR bump';
}

// ------------------------------------------------------------------------------------------------ the draft

/** The text of a draft (without the status line) for sorted commits. */
export function draftText({ sorted, since, major }) {
  const sections = [['breaking', 'Breaking changes'], ['new', 'New'], ['fixed', 'Fixed'], ['other', 'Other']];
  const out = [`# DRAFT, NOT APPROVED: changes ${since ? `since ${since}` : 'in the whole history (no stable release yet)'}`, ''];
  out.push('Made by `make release-notes-draft` from commit messages. It is a starting point, not release notes.');
  out.push('The lead rewrites it in plain language (what a reader of the release page needs, no ticket numbers), the owner reads and corrects it and then approves it with `make release-notes-approve FILE=<this file>`.');
  out.push('Delete this paragraph and the words "DRAFT, NOT APPROVED" from the heading; approval refuses a text that still holds them.', '');
  if (sorted.breaking.length) out.push(`**BREAKING CHANGE: this release needs ${bumpNeeded(major)}.**`, '');
  else out.push('No breaking change found: any version bump is allowed.', '');
  const listed = sections.reduce((n, [key]) => n + sorted[key].length, 0);
  if (listed === 0) out.push('Maintenance release. Nothing to list: only chores, tests, planning documents and merges came in.', '');
  for (const [key, title] of sections) {
    if (!sorted[key].length) continue;
    out.push(`## ${title}`, '', ...sorted[key].map((l) => `- ${l}`), '');
  }
  out.push(`(${listed} listed, ${sorted.left} left out: merges, chore, test, docs(openspec).)`);
  return `${out.join('\n')}\n`;
}

/** Makes the draft for a repository. Returns { file, text, sorted, since }. Writes only `out`. */
export function makeDraft({ root, out, force = false }) {
  const base = resolve(root);
  const file = resolve(base, out ?? DEFAULT_DRAFT);
  if (existsSync(file) && !force) {
    throw new NotesError(`${file} already exists and may hold the lead's rewrite or the owner's approval: move it away, choose another file with --out (OUT=...), or overwrite it on purpose with --force (FORCE=1)`);
  }
  const last = lastStableTag(base);
  const sorted = sortCommits(commitsSince(base, last?.tag ?? null));
  let major = last ? last.major : null;
  if (major === null) {
    const pubspec = join(base, 'app', 'pubspec.yaml');
    const v = existsSync(pubspec) ? pubspecVersion(readFileSync(pubspec, 'utf8')) : null;
    major = v && /^\d+\./.test(v) ? Number(v.split('.')[0]) : null;
  }
  const text = `${DRAFT_HEADER}\n${draftText({ sorted, since: last?.tag ?? null, major })}`;
  mkdirSync(dirname(file), { recursive: true });
  writeFileSync(file, text);
  return { file, text, sorted, since: last?.tag ?? null };
}

// ------------------------------------------------------------------------------------------------ approval

const HOW = (file) => `the owner reads the file, then approves it by hand: make release-notes-approve FILE=${file}`;

/** Splits a notes file: { status, hash, body } or { problem }. */
export function readNotes(file) {
  if (!existsSync(file) || !statSync(file).isFile()) {
    return { problem: `${file} is missing: make a draft with \`make release-notes-draft\`, have the lead rewrite it, then ${HOW(file)}` };
  }
  const text = readFileSync(file, 'utf8');
  const nl = text.indexOf('\n');
  const first = nl < 0 ? text : text.slice(0, nl);
  const m = HEADER.exec(first.replace(/\r$/, ''));
  if (!m) return { problem: `${file} has no status line (it starts with ${JSON.stringify(first.slice(0, 60))}): it was not made by \`make release-notes-draft\`, or the line was damaged. Make a draft again, then ${HOW(file)}` };
  return { status: m[1], hash: m[2] ?? null, body: nl < 0 ? '' : text.slice(nl + 1) };
}

/** Problems that stop a release for this notes file (empty list: approved and unchanged). */
export function notesProblems(file) {
  const n = readNotes(file);
  if (n.problem) return [n.problem];
  if (n.status === 'draft') return [`${file} is still a draft and is NOT APPROVED: ${HOW(file)}`];
  if (n.hash === null) return [`${file} says approved but holds no hash: approve it again (${HOW(file)})`];
  if (sha256(n.body) !== n.hash) return [`${file} was changed after the owner approved it: the owner reads it again and approves it again (${HOW(file)})`];
  if (DRAFT_MARK.test(n.body)) return [`${file} still holds the words "NOT APPROVED": ${HOW(file)}`];
  if (!n.body.trim()) return [`${file} is empty: make a draft with \`make release-notes-draft\` and ${HOW(file)}`];
  return [];
}

/** The text of an approved, unchanged notes file; throws NotesError otherwise (for release-prepare and the notes step). */
export function approvedNotes(file) {
  const problems = notesProblems(file);
  if (problems.length) throw new NotesError(problems.join('\n'));
  return readNotes(file).body;
}

/**
 * Seals the text after the status line with its hash. ONLY the owner's terminal command below, and tests, call this:
 * a test in tools/release/test scans the repository for any other caller.
 */
export function stampApproved(file) {
  const n = readNotes(file);
  if (n.problem) throw new NotesError(n.problem);
  if (DRAFT_MARK.test(n.body)) throw new NotesError(`${file} still holds the words "NOT APPROVED" (the heading and the paragraph the draft starts with): rewrite the text, delete them, then try again`);
  if (!n.body.trim()) throw new NotesError(`${file} has no text to approve`);
  writeFileSync(file, `<!-- golpo-release-notes status=approved sha256=${sha256(n.body)} -->\n${n.body}`);
  return sha256(n.body);
}

// ------------------------------------------------------------------------------------------------ CLI

function parse(argv, flags, values) {
  const opts = {};
  const rest = [];
  for (let i = 0; i < argv.length; i += 1) {
    const a = argv[i];
    if (flags.includes(a)) opts[a.slice(2)] = true;
    else if (values.includes(a) && argv[i + 1] !== undefined) { opts[a.slice(2)] = argv[i + 1]; i += 1; }
    else if (a.startsWith('--')) return null;
    else rest.push(a);
  }
  return { opts, rest };
}

function askLine(question) {
  return new Promise((done) => {
    const rl = createInterface({ input: process.stdin, output: process.stdout });
    rl.question(question, (answer) => { rl.close(); done(answer); });
  });
}

/** `io` is for tests: { stdinTTY, stdoutTTY, ask(question) => Promise<string>, write(text) }. */
export async function main(argv, io = {}) {
  const write = io.write ?? ((t) => process.stdout.write(t));
  const err = (t) => process.stderr.write(t);
  const usage = 'usage: release-notes.mjs draft [--out FILE] [--force] [--root REPO] | check FILE | approve FILE\n';
  const [command, ...args] = argv;
  try {
    if (command === 'draft') {
      const p = parse(args, ['--force'], ['--out', '--root']);
      if (!p || p.rest.length) { err(usage); return 2; }
      const root = resolve(p.opts.root ?? join(here, '..', '..'));
      const r = makeDraft({ root, out: p.opts.out, force: Boolean(p.opts.force) });
      const n = r.sorted;
      write(`wrote ${r.file}\n  since ${r.since ?? 'the first commit (no stable release tag yet)'}: ${n.breaking.length} breaking, ${n.new.length} new, ${n.fixed.length} fixed, ${n.other.length} other, ${n.left} left out\n`);
      write('  it is a DRAFT, NOT APPROVED: the lead rewrites it, the owner reads it and approves it (make release-notes-approve)\n');
      return 0;
    }
    if (command === 'check' || command === 'approve') {
      const p = parse(args, [], []);
      if (!p || p.rest.length !== 1) { err(usage); return 2; }
      const file = resolve(p.rest[0]);
      if (command === 'check') {
        const problems = notesProblems(file);
        for (const t of problems) err(`release-notes: ${t}\n`);
        if (!problems.length) write(`release notes ok: ${file} is approved and unchanged\n`);
        return problems.length ? 1 : 0;
      }
      const tty = (io.stdinTTY ?? process.stdin.isTTY) && (io.stdoutTTY ?? process.stdout.isTTY);
      if (!tty) { err('release-notes: approving needs the owner at a terminal (input and output both a terminal); nothing was approved\n'); return 1; }
      const n = readNotes(file);
      if (n.problem) { err(`release-notes: ${n.problem}\n`); return 1; }
      write(`${'-'.repeat(60)}\n${n.body}${'-'.repeat(60)}\n`);
      const answer = await (io.ask ?? askLine)('This is the text that will be published. Type "approve" to approve it, anything else cancels: ');
      if (String(answer).trim() !== 'approve') { err('release-notes: not approved\n'); return 1; }
      stampApproved(file);
      write(`approved ${file} (if it is edited again, it must be approved again)\n`);
      return 0;
    }
    err(usage);
    return 2;
  } catch (e) {
    if (!(e instanceof NotesError)) throw e;
    err(`release-notes: ${e.message}\n`);
    return 1;
  }
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  process.exitCode = await main(process.argv.slice(2));
}
