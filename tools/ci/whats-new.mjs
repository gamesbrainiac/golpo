// "What's new" in the description of a test build on the releases page (bootstrap-foundation 7.32), from docs/whats-new.md, which
// the lead writes before a push. It is not the change list of a finished release (tools/release/release-notes.mjs).
//
//   node tools/ci/whats-new.mjs output FILE            the CI job `apk`: checks the text and writes it to FILE as the job output `whats_new`
//   node tools/ci/whats-new.mjs check [BASE [HEAD]]    the lead, before a push (make whats-new-check): checks the text, shows it, and warns
//                                                      when the app changed since BASE (default origin/main) and the notes did not
//
// WHICH SECTIONS. A section is news when the last build on the releases page did not have it word for word. That build is the
// nearest earlier commit with a tag `test-<8 characters>`, not the commit before the push: the run of an earlier push may have
// failed or been dropped, and then its news was never shown. Without a new section the text is NO_NOTES: not old news, and
// not NOTHING, which only the lead can know and write.
//
// THE TEXT GOES TO A PUBLIC PAGE through the one job that may write, so problemsOf() lets only plain sentences and lists pass.
// It starts git with an argument list and nothing else, and it uses no network.
//
// Exit codes: 0 fine (also with the warning), 1 a text that is not allowed or a history that cannot be read, 2 wrong usage.
import { spawnSync } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import { mkdirSync, realpathSync, writeFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { classifyPath } from '../build-check/classify.mjs';
import { ticketsIn } from '../release/release-notes.mjs';

export const NOTES_FILE = 'docs/whats-new.md';
export const NOTHING = 'Nothing that you would notice in the app.';
export const NO_NOTES = 'No notes were written for this build.';
/** Characters in one section, and sections in one description (more than one only after pushes that made no build). */
export const MAX_SECTION = 1500;
export const MAX_SECTIONS = 5;

export class WhatsNewError extends Error {}

const HEADING = /^## (\d{4}-\d{2}-\d{2})(?: \((\d+)\))?$/;
const LINK = /https:\/\/(?:github\.com\/gamesbrainiac\/golpo|nafiulis\.me\/golpo)(?:\/[\w./-]*)?(?:#[\w-]+)?(?=[).,;*]*(?:\s|$))/g;

/** The sections of the file, newest first: [{ heading, body }]. What stands before the first `## ` is for the people who write it. */
export function sectionsOf(text) {
  return text.split(/^(?=## )/m).filter((s) => s.startsWith('## ')).map((s) => {
    const end = `${s}\n`.indexOf('\n');
    return { heading: s.slice(0, end), body: s.slice(end + 1).replace(/^\n+|\s+$/g, '') };
  });
}

/** What is wrong with one section, in words for the person who wrote it; empty when it may be published. */
export function problemsOf({ heading, body }) {
  const out = [];
  if (!HEADING.test(heading)) out.push('the heading must be a date, like "## 2026-12-29", or "## 2026-12-29 (2)" for the second one of a day');
  if (body === '') out.push(`the section is empty; when there is nothing to tell, write "${NOTHING}"`);
  if ([...body].length > MAX_SECTION) out.push(`${[...body].length} characters are too many, ${MAX_SECTION} are allowed`);
  if (/[^\P{C}\n]|\p{Zl}|\p{Zp}/u.test(body)) out.push('a tab, or a control or invisible character');
  if (/[<>]|&#?\w+;/.test(body)) out.push('HTML, or one of the characters < and >');
  if (/!\[/.test(body)) out.push('a picture');
  if (body.includes('@')) out.push('an @, which can notify somebody on GitHub');
  if (body.includes('##[')) out.push('##[, which GitHub reads as a command when the text is in a log');
  if (/```|~~~|\$\$/.test(body)) out.push('a block of code or of mathematics');
  const rest = body.replace(LINK, (url) => (url.includes('..') ? url : 'LINK')).replace(/\[[^[\]\n]+\]\(LINK\)/g, 'LINK');
  if (/:\/\/|\bwww\.|\]\s*[([:]/i.test(rest)) out.push('a link to another place than https://github.com/gamesbrainiac/golpo or https://nafiulis.me/golpo');
  const tickets = [...ticketsIn(body), ...(body.match(/(?<![\w/])#\d+/g) ?? [])];
  if (tickets.length) out.push(`an internal number (${tickets.join(', ')})`);
  if (body.split('\n').some((line) => line !== '' && !/^(?:- |  )?[\p{L}\p{N}"'“‘([*`]/u.test(line))) out.push('a line that is neither a sentence nor a point of a list ("- ...", the next line of a point starts with two spaces)');
  return out;
}

/** The text for the description. `before` is the file of the last build ('' when it had none), or null when there is no such build. */
export function whatsNew(now, before) {
  const sections = sectionsOf(now);
  if (sections.length === 0) throw new WhatsNewError(`${NOTES_FILE} has no section "## <date>" in this commit`);
  const known = before === null ? sections.slice(1) : sectionsOf(before);
  const end = sections.findIndex((s) => known.some((k) => k.heading === s.heading && k.body === s.body));
  const news = sections.slice(0, end === -1 ? undefined : end).slice(0, MAX_SECTIONS);
  // the newest section is checked even when it is not news, so that a mistake does not wait for the next one
  for (const s of news.length ? news : sections.slice(0, 1)) {
    const problems = problemsOf(s);
    if (problems.length) throw new WhatsNewError(`${NOTES_FILE}, section "${s.heading.slice(0, 40).replace(/[[:]/g, '?')}": ${problems.join('; ')}`);
  }
  const order = sections.map((s) => HEADING.exec(s.heading)).map((m) => (m ? `${m[1]} ${(m[2] ?? '1').padStart(4, '0')}` : ''));
  if (order.length > 1 && order[0] <= order[1]) throw new WhatsNewError(`${NOTES_FILE}: the newest section must be the first one, with a heading of its own`);
  if (news.length === 0) return NO_NOTES;
  return news.map((s) => s.body).filter((body) => body !== NOTHING).join('\n\n') || NOTHING;
}

/** The line format of $GITHUB_OUTPUT for a text of several lines. The end mark is random, so no text can end it early and add an output. */
export function asOutput(text, mark = `end-${randomBytes(16).toString('hex')}`) {
  if (text.includes(mark)) throw new WhatsNewError('the end mark is in the text');
  return `whats_new<<${mark}\n${text}\n${mark}\n`;
}

// ------------------------------------------------------------------------------------------------------------------- git

function repository(root) {
  const git = (...args) => spawnSync('git', ['-C', root, '-c', 'core.quotepath=off', ...args], { encoding: 'utf8', maxBuffer: 1 << 28 });
  const must = (...args) => {
    const r = git(...args);
    if (r.status !== 0) throw new WhatsNewError(`git ${args[0]} failed: ${(r.stderr || r.error?.message || '').trim()}`);
    return r.stdout;
  };
  const commit = (ref) => must('rev-parse', '--verify', '--end-of-options', `${ref}^{commit}`).trim();
  return {
    must,
    commit,
    /** The notes at a commit; '' when it has none. */
    notes: (at) => (must('ls-tree', '--name-only', at, '--', NOTES_FILE).trim() ? must('show', `${at}:${NOTES_FILE}`) : ''),
    /** The nearest earlier commit that has a build on the releases page, or null. */
    lastBuild(head) {
      if (must('rev-parse', '--is-shallow-repository').trim() !== 'false') throw new WhatsNewError('the checkout has no history, so the last test build cannot be found (fetch-depth: 0)');
      const built = new Set(must('for-each-ref', '--format=%(refname:strip=2) %(objectname)', 'refs/tags/test-*').split('\n').map((l) => l.split(' '))
        .filter(([tag, sha]) => /^test-[0-9a-f]{8}$/.test(tag) && sha.startsWith(tag.slice(5))).map(([, sha]) => sha));
      return must('rev-list', '--topo-order', head).split('\n').find((sha) => sha !== head && built.has(sha)) ?? null;
    },
  };
}

export function main(argv, { root = resolve(dirname(fileURLToPath(import.meta.url)), '../..'), out = (line) => process.stdout.write(`${line}\n`) } = {}) {
  const [command, ...args] = argv;
  const repo = repository(root);
  try {
    if (command === 'output' && args.length === 1) {
      const head = repo.commit('HEAD');
      const last = repo.lastBuild(head);
      const text = whatsNew(repo.notes(head), last && repo.notes(last));
      const file = resolve(root, args[0]);
      mkdirSync(dirname(file), { recursive: true });
      writeFileSync(file, asOutput(text));
      out(`what's new since ${last ? `the test build of ${last.slice(0, 8)}` : 'the beginning (no earlier test build)'}:\n\n${text}`);
      return 0;
    }
    if (command === 'check' && args.length <= 2) {
      const [base, head] = [repo.commit(args[0] || 'origin/main'), repo.commit(args[1] || 'HEAD')];
      const [before, now] = [repo.notes(base), repo.notes(head)];
      out(`what's new since ${base.slice(0, 8)}, as the releases page will say it:\n\n${whatsNew(now, before)}\n`);
      const changed = repo.must('diff', '--name-only', '--no-renames', `${base}...${head}`).split('\n').filter((p) => p && classifyPath(p).android);
      const same = JSON.stringify(sectionsOf(before)[0]) === JSON.stringify(sectionsOf(now)[0]);
      if (changed.length && same) {
        out(`WARNING: ${changed.length} files that reach the app changed, and ${NOTES_FILE} has no new section:`);
        for (const p of changed.slice(0, 8)) out(`  ${p}`);
        if (changed.length > 8) out(`  and ${changed.length - 8} more`);
        out(`Add a section, or "${NOTHING}" as the text of one when that is true.`);
      } else out(changed.length ? 'whats-new: the app changed and the notes have a new section' : 'whats-new: nothing that reaches the app changed');
      return 0;
    }
  } catch (e) {
    if (!(e instanceof WhatsNewError)) throw e;
    out(`whats-new: ${e.message}`);
    return 1;
  }
  out('usage: node tools/ci/whats-new.mjs output FILE | check [BASE [HEAD]]');
  return 2;
}

if (process.argv[1] && realpathSync(process.argv[1]) === realpathSync(fileURLToPath(import.meta.url))) process.exitCode = main(process.argv.slice(2));
