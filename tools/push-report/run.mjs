// `make push-report` (bootstrap-foundation task 7.7): what the owner should look at before a push, in plain words.
// Reads git only (no fetch, no network, no push). It covers the commits BASE..HEAD and the files changed since their
// merge base.
//   BASE   the ref to compare with (default origin/main)       HEAD   the commit to be pushed (default HEAD)
// Listed: changed guardrail files (the paths of CODEOWNERS; a weakened threshold or rule stands out), the findings of
// tools/guardrails/test-removal.mjs, and commit subjects that are not Conventional Commits.
// Exit codes (owner decision of 2026-12-26: the list is SHOWN with the push and does not hold it up):
//   0  the report was made; guardrail files and removed tests do not change it
//   1  a commit subject is not conventional, or the report could not be made (unknown base, no CODEOWNERS, git failed)
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { detect, formatFinding } from '../guardrails/test-removal.mjs';
import { ownerOf, parseCodeowners } from './codeowners.mjs';
import { assess } from './weakened.mjs';

export const EXAMPLE = 'feat(player): add the sleep timer (PLY-123)';
// The types this repository really uses (every non-merge subject of main passes) plus the rest of the standard set.
const CONVENTIONAL = /^(feat|fix|docs|style|refactor|perf|test|build|ci|chore|revert)(\([^)\s][^)]*\))?!?: \S/;
const GIT_GENERATED = /^(Revert "|fixup! |squash! |amend! )/;
export const isConventional = (subject) => CONVENTIONAL.test(subject) || GIT_GENERATED.test(subject);

class ReportError extends Error {}

function makeGit(root) {
  return (...args) => execFileSync('git', ['-C', root, ...args], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'], maxBuffer: 256 * 1024 * 1024 });
}

const plural = (n, one, many = `${one}s`) => `${n} ${n === 1 ? one : many}`;

/** Builds the report. Returns `{ code, out }`; never throws. */
export function report({ root = process.cwd(), base = 'origin/main', head = 'HEAD' } = {}) {
  try {
    return build(root, base, head);
  } catch (error) {
    const why = error instanceof ReportError ? error.message : `git failed: ${(error.stderr || error.message).toString().trim()}`;
    return { code: 1, out: `Push report: NOT MADE. ${why}\n` };
  }
}

function build(root, base, head) {
  const git = makeGit(root);
  const resolve = (ref, what) => {
    try {
      return git('rev-parse', '--verify', '--quiet', `${ref}^{commit}`).trim();
    } catch {
      throw new ReportError(`The ${what} "${ref}" is not known in this repository (nothing is fetched). Fetch it yourself or pass BASE=<ref>.`);
    }
  };
  const baseSha = resolve(base, 'base');
  const headSha = resolve(head, 'commit to push');
  let mergeBase;
  try {
    mergeBase = git('merge-base', baseSha, headSha).trim();
  } catch {
    throw new ReportError(`"${base}" and "${head}" have no common history.`);
  }
  const short = (s) => s.slice(0, 8);

  // commits
  const log = git('log', '--format=%H%x1f%P%x1f%s', `${baseSha}..${headSha}`).split('\n').filter(Boolean).map((l) => {
    const [sha, parents, subject] = l.split('\x1f');
    return { sha, merge: parents.trim().split(' ').filter(Boolean).length > 1, subject };
  });
  const behind = Number(git('rev-list', '--count', `${headSha}..${baseSha}`).trim());
  const badSubjects = log.filter((c) => !c.merge && !isConventional(c.subject));

  // guardrail files
  const show = (ref, path) => {
    try {
      return git('show', `${ref}:${path}`);
    } catch {
      return null;
    }
  };
  const ownersText = [show(baseSha, 'CODEOWNERS'), show(headSha, 'CODEOWNERS')].filter((t) => t !== null);
  if (ownersText.length === 0) throw new ReportError('There is no CODEOWNERS file, so the guardrail files are not defined.');
  // The paths of the base AND of the pushed commit count, so removing a path from CODEOWNERS does not hide a change.
  const entries = ownersText.flatMap(parseCodeowners);
  const changes = parseDiff(git('diff', '--numstat', '-M', '-z', mergeBase, headSha), git('diff', '--name-status', '-M', '-z', mergeBase, headSha));
  const guard = [];
  for (const c of changes) {
    const owner = ownerOf(entries, c.path) ?? (c.from ? ownerOf(entries, c.from) : null);
    if (!owner) continue;
    const before = c.status === 'A' ? null : show(mergeBase, c.from ?? c.path);
    const after = c.status === 'D' ? null : show(headSha, c.path);
    const { weakened } = assess(c.path, before, after);
    guard.push({ ...c, what: owner.what, weakened });
  }
  guard.sort((a, b) => Number(b.weakened.length > 0 || b.status === 'D') - Number(a.weakened.length > 0 || a.status === 'D') || a.path.localeCompare(b.path));

  // tests
  const findings = detect({ root, base: baseSha, head: headSha });

  // the text
  const weakCount = guard.filter((g) => g.weakened.length > 0).length;
  const lookAt = [];
  if (weakCount) lookAt.push(`${plural(weakCount, 'weakened guardrail')}`);
  if (guard.length - weakCount) lookAt.push(plural(guard.length - weakCount, 'other guardrail file'));
  if (findings.length) lookAt.push(plural(findings.length, 'removed or skipped test'));
  const head1 = `Push report: ${plural(log.length, 'commit')} (${base}..${head === 'HEAD' ? 'HEAD' : head}). ` +
    (lookAt.length ? `Look at: ${lookAt.join(', ')}.` : 'Nothing to look at.') +
    (badSubjects.length ? ` ${plural(badSubjects.length, 'commit subject')} must be fixed first.` : '');
  const out = [head1];
  if (behind > 0) out.push(`Note: ${base} is ${plural(behind, 'commit')} ahead of ${head}; the push would need those first.`);
  if (guard.length) {
    out.push('', 'Guardrail files that changed (shown, they do not hold up the push):');
    for (const g of guard) {
      const size = g.status === 'A' ? 'new file' : g.status === 'D' ? 'DELETED' : `+${g.added} -${g.removed} lines${g.from ? `, moved from ${g.from}` : ''}`;
      const tag = g.status === 'D' ? 'REMOVED ' : g.weakened.length ? 'WEAKENED' : 'changed ';
      out.push(`  ${tag}  ${g.path}: ${g.what || 'a guardrail file'} (${size})`);
      for (const w of g.weakened) out.push(`            ${w}`);
    }
  }
  if (findings.length) {
    out.push('', 'Tests removed or skipped (shown, they do not hold up the push):');
    for (const f of findings) out.push(`  ${formatFinding(f)}`);
  }
  if (badSubjects.length) {
    out.push('', 'Commit subjects that are not Conventional Commits (these stop the push):');
    for (const c of badSubjects) out.push(`  ${short(c.sha)} ${c.subject}`);
    out.push(`  A valid subject looks like: ${EXAMPLE}`);
  }
  return { code: badSubjects.length ? 1 : 0, out: `${out.join('\n')}\n` };
}

/** `git diff --numstat -M -z` and `--name-status -M -z` into [{status, path, from, added, removed}]. */
function parseDiff(numstat, nameStatus) {
  const stats = new Map();
  const n = numstat.split('\0');
  for (let i = 0; i < n.length; ) {
    const m = /^(\d+|-)\t(\d+|-)\t(.*)$/.exec(n[i]);
    if (!m) {
      i++;
      continue;
    }
    const path = m[3] === '' ? n[i + 2] : m[3];
    stats.set(path, { added: m[1] === '-' ? 0 : Number(m[1]), removed: m[2] === '-' ? 0 : Number(m[2]) });
    i += m[3] === '' ? 3 : 1;
  }
  const s = nameStatus.split('\0');
  const out = [];
  for (let i = 0; i < s.length && s[i] !== ''; ) {
    const status = s[i][0];
    if (status === 'R' || status === 'C') {
      out.push({ status: 'R', from: s[i + 1], path: s[i + 2], ...(stats.get(s[i + 2]) ?? { added: 0, removed: 0 }) });
      i += 3;
    } else {
      out.push({ status, path: s[i + 1], ...(stats.get(s[i + 1]) ?? { added: 0, removed: 0 }) });
      i += 2;
    }
  }
  return out;
}

export function main(argv, env = process.env, { out = (s) => process.stdout.write(s) } = {}) {
  const opts = { root: env.PUSH_REPORT_ROOT || process.cwd(), base: env.BASE || 'origin/main', head: env.HEAD || 'HEAD' };
  for (let i = 0; i < argv.length; i += 2) {
    const key = argv[i]?.replace(/^--/, '');
    if (!['base', 'head', 'root'].includes(key) || argv[i + 1] === undefined) {
      out('usage: node tools/push-report/run.mjs [--base REF] [--head REF] [--root DIR]  (or BASE=, HEAD= in the environment)\n');
      return 1;
    }
    opts[key] = argv[i + 1];
  }
  const r = report(opts);
  out(r.out);
  return r.code;
}

if (process.argv[1] === fileURLToPath(import.meta.url)) process.exitCode = main(process.argv.slice(2));
