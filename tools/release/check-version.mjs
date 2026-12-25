// Release version consistency check (add-open-distribution task 4.2, spec "Version consistency").
//
// Given a tag it checks, and reports one line per problem (all problems, not just the first):
//   - the tag format (via version.mjs: v<major>.<minor>.<patch> or -rc.<n>, version code limits);
//   - `version:` in app/pubspec.yaml has the same version name as the tag (the `+build` part is ignored:
//     the code is computed from the tag and passed as --build-number, design D2);
//   - CHANGELOG.md has a heading for that version: `## 1.4.0`, `## v1.4.0`, `## [1.4.0]`, each optionally
//     followed by ` - <date>`;
//   - with --ledger, the computed version code is greater than every code in the checksums ledger;
//   - the tagged commit is an ancestor of the default branch (local `git merge-base --is-ancestor`).
// It only reads files and runs local read-only git commands: no tag is created, nothing is edited,
// there is no network access.
//
// CLI: node check-version.mjs <tag> [--root <repo>] [--pubspec <file>] [--changelog <file>]
//        [--ledger <checksums dir>] [--commit <ref>] [--default-branch <ref>] [--no-ancestry]
//   --root            repository root (default: two levels above this file)
//   --commit          the commit the tag points at (default: <tag> when it exists, else HEAD)
//   --default-branch  default branch ref (default origin/main)
// Exit 0 when everything agrees (prints `version check ok: <name> <code>`); exit 1 with one line
// `check-version: <problem>` per problem on stderr; exit 2 on bad usage.
import { spawnSync } from 'node:child_process';
import { existsSync, readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { VersionError, computeReleaseVersion } from './version.mjs';

const here = dirname(fileURLToPath(import.meta.url));

function git(root, args) {
  const r = spawnSync('git', ['-C', root, ...args], { encoding: 'utf8' });
  return { status: r.status ?? 1, out: (r.stdout ?? '').trim(), err: (r.stderr ?? '').trim() };
}

/** The application version name from a pubspec's top-level `version:` (without `+build`), or null. */
export function pubspecVersion(text) {
  const m = /^version:[ \t]*['"]?([^\s'"+#]+)(?:\+[^\s'"#]*)?['"]?[ \t]*(?:#.*)?$/m.exec(text);
  return m ? m[1] : null;
}

/** True when a changelog has a level-2 heading for the version name. */
export function hasChangelogHeading(text, name) {
  const escaped = name.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  return new RegExp(`^##[ \\t]+\\[?v?${escaped}\\]?(?:[ \\t]+-[ \\t]+\\S.*|[ \\t]*)$`, 'm').test(text);
}

/**
 * Run every check; returns { ok, name, code, problems: string[] }. Options: root, pubspec, changelog,
 * ledgerDir, commit, defaultBranch (default 'origin/main'), ancestry (default true).
 */
export function checkVersion(tag, options = {}) {
  const root = resolve(options.root ?? join(here, '..', '..'));
  const pubspec = options.pubspec ?? join(root, 'app', 'pubspec.yaml');
  const changelog = options.changelog ?? join(root, 'CHANGELOG.md');
  const problems = [];
  let v;
  try {
    v = computeReleaseVersion(tag, { ledgerDir: options.ledgerDir });
  } catch (e) {
    if (!(e instanceof VersionError)) throw e;
    problems.push(e.message);
    // A bad tag cannot be compared with anything else; a bad ledger or code still lets us compare the name.
    try {
      v = computeReleaseVersion(tag);
    } catch {
      return { ok: false, name: null, code: null, problems };
    }
  }

  if (!existsSync(pubspec)) {
    problems.push(`${pubspec} does not exist`);
  } else {
    const found = pubspecVersion(readFileSync(pubspec, 'utf8'));
    if (found === null) problems.push(`${pubspec} has no \`version:\` line`);
    else if (found !== v.name) problems.push(`tag ${tag} says ${v.name} but pubspec.yaml says ${found}`);
  }

  if (!existsSync(changelog)) {
    problems.push(`${changelog} does not exist, so it has no heading for ${v.name}`);
  } else if (!hasChangelogHeading(readFileSync(changelog, 'utf8'), v.name)) {
    problems.push(`tag ${tag} says ${v.name} but ${changelog} has no heading "## ${v.name}" (or "## [${v.name}]")`);
  }

  if (options.ancestry !== false) {
    const branch = options.defaultBranch ?? 'origin/main';
    const ref = options.commit ?? (git(root, ['rev-parse', '--verify', '--quiet', `refs/tags/${tag}^{commit}`]).status === 0 ? tag : 'HEAD');
    const commit = git(root, ['rev-parse', '--verify', '--quiet', `${ref}^{commit}`]);
    const tip = git(root, ['rev-parse', '--verify', '--quiet', `${branch}^{commit}`]);
    if (commit.status !== 0) problems.push(`commit ${ref} cannot be resolved in ${root}`);
    else if (tip.status !== 0) problems.push(`default branch ${branch} cannot be resolved in ${root}`);
    else if (git(root, ['merge-base', '--is-ancestor', commit.out, tip.out]).status !== 0) {
      problems.push(`tag ${tag} points to ${commit.out.slice(0, 12)}, which is not on the default branch ${branch}`);
    }
  }
  return { ok: problems.length === 0, name: v.name, code: v.code, problems };
}

function usage(reason) {
  process.stderr.write(`check-version: ${reason}; usage: check-version.mjs <tag> [--root <repo>] [--pubspec <file>] [--changelog <file>] [--ledger <dir>] [--commit <ref>] [--default-branch <ref>] [--no-ancestry]\n`);
  return 2;
}

function main(argv) {
  const positional = [];
  const options = {};
  const valued = { '--root': 'root', '--pubspec': 'pubspec', '--changelog': 'changelog', '--ledger': 'ledgerDir', '--commit': 'commit', '--default-branch': 'defaultBranch' };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a in valued) {
      if (i + 1 >= argv.length) return usage(`${a} needs a value`);
      options[valued[a]] = argv[++i];
    } else if (a === '--no-ancestry') options.ancestry = false;
    else if (a.startsWith('--')) return usage(`unknown option ${a}`);
    else positional.push(a);
  }
  if (positional.length !== 1) return usage('expected exactly one tag');
  const r = checkVersion(positional[0], options);
  if (!r.ok) {
    for (const p of r.problems) process.stderr.write(`check-version: ${p}\n`);
    return 1;
  }
  process.stdout.write(`version check ok: ${r.name} ${r.code}\n`);
  return 0;
}

if (process.argv[1] === fileURLToPath(import.meta.url)) process.exitCode = main(process.argv.slice(2));
