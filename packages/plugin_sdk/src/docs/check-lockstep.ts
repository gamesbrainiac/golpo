// The docs lockstep and version checks (`npm run check:docs-lockstep`).
//
// 1. Lockstep. A change to the SDK types (`packages/plugin_sdk/types/**`), the manifest schema
//    (`packages/plugin_sdk/schema/manifest.schema.json`) or the limits (`packages/plugin_sdk/policy/limits.json`) must come
//    with a change under `docs/plugins/`. The check is a pure function of the list of changed paths. A change only to
//    generated reference pages counts as a docs change (they live under `docs/plugins/`).
//    The CLI gets the list from `--changed <path>` (repeatable) or from `git diff --name-only <base>...HEAD`, the base
//    being `--base <ref>` or the environment variable GOLPO_DOCS_BASE. With neither it says so and does not check
//    (exit 0): a local checkout has no meaningful base and the check never guesses one. So it only bites where a
//    base is supplied, that is, in the CI pipeline.
// 2. Targets. Every page's front matter `targets` must equal the host API version the types declare (the highest key of
//    `ApiMinorsUpTo` in `types/host.d.ts`, read as the docs generators read it). This part always runs. No page can
//    yet mark itself as written for an older version, although the host API is now 1.1 (there is no marker to read).
import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { Diagnostics } from './diagnostics.js';
import { GenError } from './gen-core.js';
import { apiVersionOf, loadTypeProgram } from './gen-ts.js';
import { parseFrontMatter } from './front-matter.js';
import { splitLines } from './includes.js';
import { type Layout, layoutFor } from './paths.js';
import { listPages } from './site.js';

const SDK = 'packages/plugin_sdk';
/** Files and folders (trailing slash) whose change must come with a docs change, relative to the repository root. */
export const WATCHED: readonly string[] = [`${SDK}/types/`, `${SDK}/schema/manifest.schema.json`, `${SDK}/policy/limits.json`];
export const DOCS_PREFIX = 'docs/plugins/';
export const BASE_ENV = 'GOLPO_DOCS_BASE';

export interface LockstepResult {
  /** The changed paths that are watched. */
  readonly watched: readonly string[];
  readonly problems: readonly string[];
}

const norm = (path: string): string => path.replace(/\\/g, '/').replace(/^\.\//, '');

/** Pure: given the repository-relative changed paths, fails when a watched file changed and nothing under docs/plugins did. */
export function checkLockstep(changed: readonly string[]): LockstepResult {
  const paths = changed.map(norm);
  const watched = paths.filter((path) => WATCHED.some((w) => (w.endsWith('/') ? path.startsWith(w) : path === w)));
  const docsChanged = paths.some((path) => path.startsWith(DOCS_PREFIX));
  if (watched.length === 0 || docsChanged) return { watched, problems: [] };
  return {
    watched,
    problems: [
      `the SDK types, manifest schema or limits changed but nothing under ${DOCS_PREFIX} did: update the documentation (changed: ${watched.join(', ')})`,
    ],
  };
}

/** The paths changed between `base` and HEAD, from git. */
export function gitChangedPaths(base: string, cwd: string): string[] {
  const out = execFileSync('git', ['diff', '--name-only', `${base}...HEAD`], { cwd, encoding: 'utf8' });
  return out.split('\n').filter((line) => line !== '');
}

/** Pure: the pages (name to `targets`) that do not state `version`, one problem line each. */
export function findTargetMismatches(pages: ReadonlyMap<string, string>, version: string): string[] {
  return [...pages]
    .filter(([, targets]) => targets !== version)
    .map(([page, targets]) => `${page}:1: targets "${targets}" is not the host API version the SDK types declare ("${version}")`);
}

/** Reads every page's `targets` and compares it with the version of the types. Front matter errors are problems too. */
export function checkTargets(layout: Layout): { readonly version: string; readonly pages: number; readonly problems: readonly string[] } {
  const version = apiVersionOf(loadTypeProgram(layout));
  const diag = new Diagnostics();
  const targets = new Map<string, string>();
  const pages = listPages(layout.docsDir);
  for (const page of pages) {
    const parsed = parseFrontMatter(page, splitLines(readFileSync(join(layout.docsDir, page), 'utf8')), diag);
    if (parsed.meta !== undefined) targets.set(page, parsed.meta.targets);
  }
  return { version, pages: pages.length, problems: [...diag.messages, ...findTargetMismatches(targets, version)] };
}

type Write = (text: string) => void;

const USAGE = `usage: npm run check:docs-lockstep -- [--docs <docs/plugins folder>] [--changed <path>]... [--base <git ref>]

Always checks that every page's front matter targets equals the host API version the SDK types declare.
Lockstep: with --changed (repeatable, paths relative to the repository root) or --base <ref> (or the environment
variable ${BASE_ENV}; the paths then come from git diff --name-only <ref>...HEAD), fails when the SDK types, the manifest
schema or limits.json changed and nothing under docs/plugins/ did. With neither, the lockstep part says so and is
skipped. Exit codes: 0 ok; 1 problems; 2 bad arguments.`;

/** Entry of `npm run check:docs-lockstep`. Returns the process exit code. */
export function runCheckLockstepCli(
  argv: readonly string[],
  defaults: { readonly docs: string; readonly env?: Readonly<Record<string, string | undefined>> },
  stdout: Write = (text) => process.stdout.write(text),
  stderr: Write = (text) => process.stderr.write(text),
): number {
  let docs = defaults.docs;
  let base = defaults.env?.[BASE_ENV];
  const changed: string[] = [];
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i] ?? '';
    const value = (name: string): string | undefined => (arg.startsWith(`${name}=`) ? arg.slice(name.length + 1) : argv[++i]);
    if (arg === '--help' || arg === '-h') {
      stdout(`${USAGE}\n`);
      return 0;
    }
    const flag = ['--docs', '--changed', '--base'].find((name) => arg === name || arg.startsWith(`${name}=`));
    if (flag === undefined) {
      stderr(`unknown argument: ${arg}\n${USAGE}\n`);
      return 2;
    }
    const given = value(flag);
    if (given === undefined || given === '') {
      stderr(`${flag} needs a value\n`);
      return 2;
    }
    if (flag === '--docs') docs = given;
    else if (flag === '--changed') changed.push(given);
    else base = given;
  }
  if (base === '') base = undefined;
  const layout = layoutFor(docs);
  const problems: string[] = [];

  try {
    const targets = checkTargets(layout);
    problems.push(...targets.problems);
    if (targets.problems.length === 0) stdout(`docs targets: ${targets.pages} pages all target host API ${targets.version}\n`);
  } catch (error) {
    if (!(error instanceof GenError)) throw error;
    stderr(`the host API version cannot be read: ${error.message}\n`);
    return 1;
  }

  let paths: string[] | undefined = changed.length > 0 ? changed : undefined;
  if (paths === undefined && base !== undefined) {
    try {
      paths = gitChangedPaths(base, layout.repoRoot);
    } catch (error) {
      stderr(`cannot list the files changed since ${base}: ${error instanceof Error ? error.message : String(error)}\n`);
      return 1;
    }
  }
  if (paths === undefined) {
    stdout(`docs lockstep: not checked, no base given (pass --base <ref> or set ${BASE_ENV}; the CI pipeline does)\n`);
  } else {
    const lockstep = checkLockstep(paths);
    problems.push(...lockstep.problems);
    if (lockstep.problems.length === 0) stdout(`docs lockstep: ok (${lockstep.watched.length} watched file${lockstep.watched.length === 1 ? '' : 's'} changed, ${paths.length} changed in all)\n`);
  }

  if (problems.length > 0) {
    stderr(`${problems.join('\n')}\n`);
    return 1;
  }
  return 0;
}
