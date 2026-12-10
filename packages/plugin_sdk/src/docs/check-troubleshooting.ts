// The troubleshooting coverage check (`npm run check:docs-troubleshooting`).
//
// The troubleshooting guide (`guides/troubleshooting.md`) has one entry for each error code of the error code
// reference. An entry is a heading of level 2 to 6 that contains the code in backticks, for example
// "### `manifest.missing-field`" or "### The host says `auth-required`". The check fails when a code has no entry
// and when the guide has an entry for a code that no longer exists. Headings inside code fences do not count.
//
// While the guide is not written the check passes with a notice, so the gate stays green. It becomes strict by
// itself on the day the file exists; `--require` makes a missing guide an error too.
import { existsSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { type ErrorCatalogue, loadErrorCatalogue } from './gen-errors.js';
import { GenError } from './gen-core.js';
import { type Layout, layoutFor } from './paths.js';

export const GUIDE = 'guides/troubleshooting.md';

export interface CheckResult {
  /** True when the guide exists. */
  readonly present: boolean;
  /** One line per problem, each starting with the page (and the line, for a stale entry). Empty when the check passes. */
  readonly problems: readonly string[];
  /** How many codes the reference has, by family. */
  readonly counts: { readonly runtime: number; readonly validation: number };
}

interface Heading {
  readonly line: number;
  readonly text: string;
}

/** The headings of level 2 to 6 outside code fences and front matter. */
export function headingsOf(source: string): Heading[] {
  const out: Heading[] = [];
  let fence: string | undefined;
  source.split('\n').forEach((raw, index) => {
    const line = raw.trimEnd();
    const mark = /^\s*(`{3,}|~{3,})/.exec(line)?.[1];
    if (mark !== undefined) {
      if (fence === undefined) fence = mark;
      else if (mark.startsWith(fence[0] ?? '') && mark.length >= fence.length) fence = undefined;
      return;
    }
    if (fence !== undefined) return;
    const heading = /^#{2,6}\s+(.*?)\s*#*$/.exec(line);
    if (heading !== null) out.push({ line: index + 1, text: heading[1] ?? '' });
  });
  return out;
}

const ticked = (text: string): string[] => [...text.matchAll(/`([^`]+)`/g)].map((match) => match[1] ?? '');

/** Words after a family prefix that name a file, not an error code: "manifest.json". */
const FILE_SUFFIXES = new Set(['json']);

/** The tokens of a heading that claim to be an error code the catalogue does not have. */
function unknownCodes(headingText: string, catalogue: ErrorCatalogue): string[] {
  const families = new Set(catalogue.validation.map((entry) => entry.name.split('.')[0]));
  const known = new Set<string>([
    ...catalogue.validation.map((entry) => entry.name),
    ...catalogue.runtime.map((entry) => entry.name),
    ...catalogue.runtime.flatMap((entry) => entry.reasons.map((reason) => reason.name)),
    ...catalogue.problems.map((problem) => problem.name),
  ]);
  const tokens = ticked(headingText);
  return tokens.filter((token) => {
    if (known.has(token)) return false;
    const [family, rest] = token.split('.');
    if (rest !== undefined && families.has(family) && /^[a-z]+(?:-[a-z]+)*$/.test(rest) && !FILE_SUFFIXES.has(rest)) return true;
    // A heading that is nothing but one kebab-case word is taken for a run-time code or reason.
    return tokens.length === 1 && headingText.trim() === `\`${token}\`` && /^[a-z]+(?:-[a-z]+)+$/.test(token);
  });
}

/** Checks the guide of the docs folder against the catalogue. */
export function checkTroubleshooting(layout: Layout): CheckResult {
  const catalogue = loadErrorCatalogue(layout);
  const counts = { runtime: catalogue.runtime.length, validation: catalogue.validation.length };
  const file = join(layout.docsDir, GUIDE);
  if (!existsSync(file)) return { present: false, problems: [], counts };
  const headings = headingsOf(readFileSync(file, 'utf8'));
  const problems: string[] = [];
  const names = [...catalogue.validation.map((entry) => entry.name), ...catalogue.runtime.map((entry) => entry.name)];
  for (const name of names) {
    if (!headings.some((heading) => ticked(heading.text).includes(name))) {
      problems.push(`${GUIDE}: no entry for the error code ${name}: add a heading that contains \`${name}\``);
    }
  }
  for (const heading of headings) {
    for (const token of unknownCodes(heading.text, catalogue)) {
      problems.push(`${GUIDE}:${heading.line}: the entry for \`${token}\` is stale: the error code reference has no such code`);
    }
  }
  return { present: true, problems, counts };
}

type Write = (text: string) => void;

const USAGE = `usage: npm run check:docs-troubleshooting -- [--docs <docs/plugins folder>] [--require]

Checks that ${GUIDE} has an entry (a heading with the code in backticks) for every error code of
reference/errors.md and no entry for a code that does not exist. Without the guide the check passes with a notice;
--require turns a missing guide into an error.
Exit codes: 0 ok; 1 problems found; 2 bad arguments.`;

/** Entry of `npm run check:docs-troubleshooting`. Returns the process exit code. */
export function runCheckTroubleshootingCli(
  argv: readonly string[],
  defaults: { readonly docs: string },
  stdout: Write = (text) => process.stdout.write(text),
  stderr: Write = (text) => process.stderr.write(text),
): number {
  let docs = defaults.docs;
  let require = false;
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i] ?? '';
    if (arg === '--help' || arg === '-h') {
      stdout(`${USAGE}\n`);
      return 0;
    }
    if (arg === '--require') require = true;
    else if (arg === '--docs' || arg.startsWith('--docs=')) {
      const value = arg.startsWith('--docs=') ? arg.slice(7) : argv[++i];
      if (value === undefined || value === '') {
        stderr('--docs needs a folder\n');
        return 2;
      }
      docs = value;
    } else {
      stderr(`unknown argument: ${arg}\n${USAGE}\n`);
      return 2;
    }
  }
  let result: CheckResult;
  try {
    result = checkTroubleshooting(layoutFor(docs));
  } catch (error) {
    if (error instanceof GenError) {
      stderr(`${GUIDE}: cannot read the error codes: ${error.message}\n`);
      return 1;
    }
    throw error;
  }
  const { runtime, validation } = result.counts;
  if (!result.present) {
    if (require) {
      stderr(`${GUIDE}: the troubleshooting guide does not exist; write it with an entry for each of the ${validation + runtime} error codes\n`);
      return 1;
    }
    stdout(`${GUIDE}: not written yet, so the check has nothing to compare (${validation} validation codes and ${runtime} run-time error codes will need an entry); it fails on missing or stale entries once the page exists\n`);
    return 0;
  }
  if (result.problems.length > 0) {
    stderr(`${result.problems.join('\n')}\n`);
    return 1;
  }
  stdout(`${GUIDE}: every one of the ${validation} validation codes and ${runtime} run-time error codes has an entry, and no entry is stale\n`);
  return 0;
}
