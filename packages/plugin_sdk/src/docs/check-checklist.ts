// The review checklist check (`npm run check:docs-checklist`).
//
// The publishing guide (`guides/publishing.md`) ends with a review checklist. Each item must name the command or the
// check that proves it, so an author can run the proof instead of trusting a claim. An item is a list entry of the
// section "Review checklist". It passes when it has the word "Proof:" followed, in the same item, by an inline code
// span that starts with a command a reader can run (see COMMANDS). The check also needs at least MIN_ITEMS items, so
// an emptied section cannot pass.
import { existsSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { type Layout, layoutFor } from './paths.js';

export const GUIDE = 'guides/publishing.md';
export const SECTION = 'Review checklist';
export const MIN_ITEMS = 5;

/** The first word of a code span that counts as a command or a check. */
export const COMMANDS = ['golpo-plugin', 'npm', 'npx', 'git', 'grep', 'shasum', 'sha256sum', 'node', 'make', 'test', 'diff'];

export interface ChecklistItem {
  /** The 1-based line of the item's first line. */
  readonly line: number;
  readonly text: string;
}

export interface CheckResult {
  readonly present: boolean;
  readonly items: readonly ChecklistItem[];
  /** One line per problem, each starting with the page and the line. Empty when the check passes. */
  readonly problems: readonly string[];
}

/** The list items of the section `## <SECTION>`, outside code fences. A continuation line joins its item. */
export function checklistItems(source: string): { readonly found: boolean; readonly items: ChecklistItem[] } {
  const items: ChecklistItem[] = [];
  let fence: string | undefined;
  let inSection = false;
  let found = false;
  let current: { line: number; text: string } | undefined;
  const flush = (): void => {
    if (current !== undefined) items.push(current);
    current = undefined;
  };
  source.split('\n').forEach((raw, index) => {
    const mark = /^\s*(`{3,}|~{3,})/.exec(raw)?.[1];
    if (mark !== undefined) {
      if (fence === undefined) fence = mark;
      else if (mark.startsWith(fence[0] ?? '') && mark.length >= fence.length) fence = undefined;
      return;
    }
    if (fence !== undefined) return;
    const heading = /^(#{1,6})\s+(.*?)\s*#*$/.exec(raw);
    if (heading !== null) {
      flush();
      inSection = heading[1] === '##' && (heading[2] ?? '').replace(/[`*]/g, '') === SECTION;
      if (inSection) found = true;
      return;
    }
    if (!inSection) return;
    const item = /^\s*(?:[-*]|\d+\.)\s+(.*)$/.exec(raw);
    if (item !== null) {
      flush();
      current = { line: index + 1, text: item[1] ?? '' };
    } else if (current !== undefined && raw.trim() !== '') current.text += ` ${raw.trim()}`;
    else if (raw.trim() === '') flush();
  });
  flush();
  return { found, items };
}

/** Whether the item names a command or check after "Proof:". */
export function namesProof(text: string): boolean {
  const at = text.indexOf('Proof:');
  if (at < 0) return false;
  const spans = [...text.slice(at).matchAll(/`([^`]+)`/g)].map((match) => (match[1] ?? '').trim());
  return spans.some((span) => COMMANDS.includes(span.split(/\s+/)[0] ?? ''));
}

/** Checks the checklist of a page's source text. `label` names the page in problems. */
export function checkChecklistSource(source: string, label: string = GUIDE): readonly string[] {
  const { found, items } = checklistItems(source);
  if (!found) return [`${label}: no "## ${SECTION}" section`];
  const problems: string[] = [];
  if (items.length < MIN_ITEMS) problems.push(`${label}: the checklist has ${items.length} items, at least ${MIN_ITEMS} are required`);
  for (const item of items) {
    if (!namesProof(item.text)) {
      problems.push(`${label}:${item.line}: a checklist item names no command or check: add "Proof:" and a code span that starts with one of ${COMMANDS.join(', ')}`);
    }
  }
  return problems;
}

/** Checks the guide of a docs folder. */
export function checkChecklist(layout: Layout): CheckResult {
  const file = join(layout.docsDir, GUIDE);
  if (!existsSync(file)) return { present: false, items: [], problems: [`${GUIDE}: the publishing guide does not exist`] };
  const source = readFileSync(file, 'utf8');
  return { present: true, items: checklistItems(source).items, problems: checkChecklistSource(source) };
}

type Write = (text: string) => void;

const USAGE = `usage: npm run check:docs-checklist -- [--docs <docs/plugins folder>]

Checks that every item of the "${SECTION}" section of ${GUIDE} names the command or check that proves it:
"Proof:" followed by a code span that starts with ${COMMANDS.join(', ')}.
Exit codes: 0 ok; 1 problems found; 2 bad arguments.`;

/** Entry of `npm run check:docs-checklist`. Returns the process exit code. */
export function runCheckChecklistCli(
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
  const result = checkChecklist(layoutFor(docs));
  if (result.problems.length > 0) {
    stderr(`${result.problems.join('\n')}\n`);
    return 1;
  }
  stdout(`${GUIDE}: all ${result.items.length} checklist items name the command or check that proves them\n`);
  return 0;
}
