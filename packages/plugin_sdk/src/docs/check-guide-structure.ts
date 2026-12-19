// The capability guide structure check (`npm run check:docs-guide-structure`).
//
// The spec (plugin-author-docs, "Per-capability guide structure") says each capability guide contains six sections:
// when to use it, the entry-point contract with field-by-field tables, a complete worked example plugin, error
// handling by host error code, testing with the SDK harness, and common mistakes. A section is a heading of level two
// whose text starts with the pattern below. The check applies to every guide of GUIDES that exists; a guide that does
// not exist yet is skipped, so the guides can land one at a time. It fails naming the guide and the missing section.
import { existsSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { type Layout, layoutFor } from './paths.js';

/** The capability guides, in the order of the spec. Each is `guides/<name>.md`. */
export const GUIDES = ['search', 'source', 'account', 'metadata', 'progress-sync', 'texts'] as const;

export interface RequiredSection {
  /** The name used in problems. */
  readonly name: string;
  /** What the heading text (without code marks) must start with. */
  readonly pattern: RegExp;
}

/** The six sections of every capability guide, from the spec's wording. The one place that lists them. */
export const REQUIRED_SECTIONS: readonly RequiredSection[] = [
  { name: 'when to use it', pattern: /^when to use/i },
  { name: 'entry-point contract', pattern: /^(the )?entry[- ]point contract/i },
  { name: 'worked example', pattern: /^(a )?(complete )?worked example/i },
  { name: 'error handling', pattern: /^error handling/i },
  { name: 'testing', pattern: /^testing/i },
  { name: 'common mistakes', pattern: /^common mistakes/i },
];

/**
 * The guides whose worked example is a first-party plugin's source, included by path (spec: "Texts guide", scenario
 * "Gutenberg is the example"). The guide must have an include directive for a file under that plugin's `src/`.
 */
export const INCLUDED_SOURCES: Readonly<Record<string, string>> = { texts: 'plugins/org.golpo.gutenberg/src/' };

/** Whether `source` has an include directive (a line of its own, outside code fences) whose path holds `folder`. */
export function includesSourceOf(source: string, folder: string): boolean {
  let fence: string | undefined;
  for (const raw of source.split('\n')) {
    const mark = /^\s*(`{3,}|~{3,})/.exec(raw)?.[1];
    if (mark !== undefined) {
      if (fence === undefined) fence = mark;
      else if (mark.startsWith(fence[0] ?? '') && mark.length >= fence.length) fence = undefined;
      continue;
    }
    if (fence !== undefined) continue;
    const path = /^<!--\s*include:\s*(\S+?)(?:\s.*)?-->$/.exec(raw.trim())?.[1];
    if (path !== undefined && path.replace(/\\/g, '/').includes(folder)) return true;
  }
  return false;
}

export const guidePage = (name: string): string => `guides/${name}.md`;

/** The text of the level-two headings of a page, outside code fences. */
export function sectionTitles(source: string): string[] {
  const titles: string[] = [];
  let fence: string | undefined;
  for (const raw of source.split('\n')) {
    const mark = /^\s*(`{3,}|~{3,})/.exec(raw)?.[1];
    if (mark !== undefined) {
      if (fence === undefined) fence = mark;
      else if (mark.startsWith(fence[0] ?? '') && mark.length >= fence.length) fence = undefined;
      continue;
    }
    if (fence !== undefined) continue;
    const heading = /^##\s+(.*?)\s*#*$/.exec(raw);
    if (heading !== null) titles.push((heading[1] ?? '').replace(/[`*_]/g, '').trim());
  }
  return titles;
}

/** The names of the required sections that a guide's source lacks. */
export function missingSections(source: string): string[] {
  const titles = sectionTitles(source);
  return REQUIRED_SECTIONS.filter((section) => !titles.some((title) => section.pattern.test(title))).map((section) => section.name);
}

export interface StructureResult {
  /** The guides that exist and were checked, as pages. */
  readonly checked: readonly string[];
  /** One line per missing section, naming the guide. Empty when the check passes. */
  readonly problems: readonly string[];
}

/** Checks the guides of a docs folder. `only` limits the check to guides named like `guides/search` or `guides/search.md`. */
export function checkGuideStructure(layout: Layout, only: readonly string[] = []): StructureResult {
  const wanted = only.map((name) => name.replace(/\\/g, '/').replace(/^\.?\//, '').replace(/\.md$/, ''));
  const checked: string[] = [];
  const problems: string[] = [];
  for (const name of GUIDES) {
    const page = guidePage(name);
    if (wanted.length > 0 && !wanted.some((w) => w === page.replace(/\.md$/, '') || w === 'guides')) continue;
    const file = join(layout.docsDir, page);
    if (!existsSync(file)) continue;
    checked.push(page);
    const source = readFileSync(file, 'utf8');
    for (const section of missingSections(source)) {
      problems.push(`${page}: no "${section}" section (a "##" heading that starts with "${section}")`);
    }
    const folder = INCLUDED_SOURCES[name];
    if (folder !== undefined && !includesSourceOf(source, folder)) {
      problems.push(`${page}: the worked example does not include the source of ${folder.replace(/\/src\/$/, '')} (an "<!-- include: ... ${folder}... -->" line)`);
    }
  }
  return { checked, problems };
}

type Write = (text: string) => void;

const USAGE = `usage: npm run check:docs-guide-structure -- [--docs <docs/plugins folder>]

Checks that every capability guide (${GUIDES.map(guidePage).join(', ')}) that exists has the six sections:
${REQUIRED_SECTIONS.map((s) => s.name).join(', ')}. A guide that does not exist yet is skipped.
Exit codes: 0 ok; 1 a section is missing; 2 bad arguments.`;

/** The text printed when the check passes. */
export function structureSummary(result: StructureResult): string {
  if (result.checked.length === 0) return 'capability guides: none to check yet';
  return `capability guides: ${result.checked.join(', ')} have all ${REQUIRED_SECTIONS.length} sections`;
}

/** Entry of `npm run check:docs-guide-structure`. Returns the process exit code. */
export function runCheckGuideStructureCli(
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
  const result = checkGuideStructure(layoutFor(docs));
  if (result.problems.length > 0) {
    stderr(`${result.problems.join('\n')}\n`);
    return 1;
  }
  stdout(`${structureSummary(result)}\n`);
  return 0;
}
