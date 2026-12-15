// The sandbox prohibition check (`npm run check:docs-prohibitions`).
//
// The security guide (`guides/security.md`) has a section "What the sandbox forbids" with one table. Its header
// cells are "Forbidden", "Reason" and "Instead". The check fails when the guide or the table is missing, when a row
// has an empty reason or an empty alternative (or one that only says "none", "n/a" or "-"), and when the table
// does not cover the five prohibitions the plugin-author-docs spec names: the file system, native code, undeclared
// network, dynamic code evaluation and timers.
import { existsSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { type Layout, layoutFor } from './paths.js';

export const GUIDE = 'guides/security.md';

/** The heading that opens the section with the table. */
export const SECTION = 'What the sandbox forbids';

const COLUMNS = ['forbidden', 'reason', 'instead'] as const;

/** The prohibitions the spec names, each with the words that show a row covers it. */
const REQUIRED: readonly { readonly name: string; readonly words: RegExp }[] = [
  { name: 'file system', words: /file system|files?\b/i },
  { name: 'native code', words: /native code/i },
  { name: 'undeclared network', words: /network/i },
  { name: 'dynamic code evaluation', words: /eval/i },
  { name: 'timers', words: /timer|setTimeout/i },
];

/** Cell texts that fill a cell without saying anything. */
const EMPTY_CELL = /^(?:|-+|n\/?a|none|nothing|tbd|todo|\?+)$/i;

export interface Row {
  readonly line: number;
  readonly cells: readonly string[];
}

export interface CheckResult {
  /** True when the guide exists. */
  readonly present: boolean;
  /** One line per problem, each starting with the page and the line. Empty when the check passes. */
  readonly problems: readonly string[];
  /** How many rows the table has. */
  readonly rows: number;
}

const splitRow = (text: string): string[] => {
  let body = text.trim();
  if (body.startsWith('|')) body = body.slice(1);
  if (body.endsWith('|') && !body.endsWith('\\|')) body = body.slice(0, -1);
  return body.split(/(?<!\\)\|/).map((cell) => cell.replace(/\\\|/g, '|').trim());
};

const isSeparator = (cells: readonly string[]): boolean => cells.length > 0 && cells.every((cell) => /^:?-{3,}:?$/.test(cell));

/** The rows (outside code fences) of the section `## SECTION`, up to the next heading of level 1 or 2. */
function sectionLines(source: string): { line: number; text: string }[] | undefined {
  const lines = source.split('\n');
  const out: { line: number; text: string }[] = [];
  let fence: string | undefined;
  let inside = false;
  let found = false;
  lines.forEach((raw, index) => {
    const text = raw.trimEnd();
    const mark = /^\s*(`{3,}|~{3,})/.exec(text)?.[1];
    if (mark !== undefined) {
      if (fence === undefined) fence = mark;
      else if (mark.startsWith(fence[0] ?? '') && mark.length >= fence.length) fence = undefined;
      return;
    }
    if (fence !== undefined) return;
    const heading = /^(#{1,6})\s+(.*?)\s*#*$/.exec(text);
    if (heading !== null) {
      const level = (heading[1] ?? '').length;
      if (level <= 2) inside = level === 2 && (heading[2] ?? '').toLowerCase() === SECTION.toLowerCase();
      if (inside) found = true;
      return;
    }
    if (inside) out.push({ line: index + 1, text });
  });
  return found ? out : undefined;
}

/** Checks the text of a security guide. */
export function checkGuideText(source: string): { problems: string[]; rows: number } {
  const problems: string[] = [];
  const lines = sectionLines(source);
  if (lines === undefined) {
    return { problems: [`${GUIDE}: no section "## ${SECTION}"`], rows: 0 };
  }
  const tableLines = lines.filter((entry) => entry.text.trimStart().startsWith('|'));
  const header = tableLines[0];
  if (header === undefined) {
    return { problems: [`${GUIDE}: the section "${SECTION}" has no table`], rows: 0 };
  }
  const names = splitRow(header.text).map((cell) => cell.toLowerCase());
  const index = COLUMNS.map((column) => names.indexOf(column));
  if (index.some((i) => i < 0)) {
    return {
      problems: [`${GUIDE}:${header.line}: the table needs the columns Forbidden, Reason and Instead, in any order; found: ${names.join(', ')}`],
      rows: 0,
    };
  }
  const [forbiddenAt, reasonAt, insteadAt] = index as [number, number, number];
  const rows: Row[] = tableLines
    .slice(1)
    .map((entry) => ({ line: entry.line, cells: splitRow(entry.text) }))
    .filter((row) => !isSeparator(row.cells));
  if (rows.length === 0) problems.push(`${GUIDE}:${header.line}: the table has no rows`);
  for (const row of rows) {
    const forbidden = row.cells[forbiddenAt] ?? '';
    const label = forbidden === '' ? 'a row with no name' : `the row "${forbidden}"`;
    if (EMPTY_CELL.test(forbidden)) problems.push(`${GUIDE}:${row.line}: ${label} does not name what is forbidden`);
    if (EMPTY_CELL.test(row.cells[reasonAt] ?? '')) problems.push(`${GUIDE}:${row.line}: ${label} has no reason`);
    if (EMPTY_CELL.test(row.cells[insteadAt] ?? '')) problems.push(`${GUIDE}:${row.line}: ${label} has no alternative`);
  }
  for (const required of REQUIRED) {
    if (!rows.some((row) => required.words.test(row.cells[forbiddenAt] ?? ''))) {
      problems.push(`${GUIDE}: no row for ${required.name}: the spec requires one`);
    }
  }
  return { problems, rows: rows.length };
}

/** Checks the guide of the docs folder. */
export function checkProhibitions(layout: Layout): CheckResult {
  const file = join(layout.docsDir, GUIDE);
  if (!existsSync(file)) return { present: false, problems: [`${GUIDE}: the security guide does not exist`], rows: 0 };
  const { problems, rows } = checkGuideText(readFileSync(file, 'utf8'));
  return { present: true, problems, rows };
}

type Write = (text: string) => void;

const USAGE = `usage: npm run check:docs-prohibitions -- [--docs <docs/plugins folder>]

Checks that the table in the section "${SECTION}" of ${GUIDE} gives every forbidden thing a reason and an
alternative, and covers the file system, native code, undeclared network, dynamic code evaluation and timers.
Exit codes: 0 ok; 1 problems found; 2 bad arguments.`;

/** Entry of `npm run check:docs-prohibitions`. Returns the process exit code. */
export function runCheckProhibitionsCli(
  argv: readonly string[],
  defaults: { readonly docs: string },
  stdout: Write = (text) => process.stdout.write(text),
  stderr: Write = (text) => process.stderr.write(text),
): number {
  let docs = defaults.docs;
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i] ?? '';
    if (arg === '--help' || arg === '-h') {
      stdout(`${USAGE}\n`);
      return 0;
    }
    if (arg === '--docs' || arg.startsWith('--docs=')) {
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
  const result = checkProhibitions(layoutFor(docs));
  if (result.problems.length > 0) {
    stderr(`${result.problems.join('\n')}\n`);
    return 1;
  }
  stdout(`${GUIDE}: all ${result.rows} prohibitions list a reason and an alternative\n`);
  return 0;
}
