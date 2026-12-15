// The plain-language style lint (`npm run lint:docs-style`).
//
// It reads every Markdown page under docs/plugins/ and checks the rules that docs/plugins/STYLE.md lists under
// "Checked rules": sentence-length, heading-case, heading-levels and glossary-first-use. A problem prints as
// `<page>:<line>: <rule>: <message>`. Front matter, fenced code, tables, HTML comments and the text of code spans
// are not prose. A code span counts as one word. Pages whose name starts with `_` are fragments and are skipped.
import { readdirSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { labelOf, type Layout, layoutFor } from './paths.js';

/** The longest prose sentence, in words. */
export const MAX_WORDS = 25;

/** Names that keep their capitals in a heading. Acronyms of two or more capitals are allowed too. */
export const PROPER_NAMES: readonly string[] = ['Golpo', 'LibriVox', 'Open Library', 'GitHub', 'Markdown', 'JSON', 'HTTPS', 'SDK', 'API', 'CLI', 'FAQ', 'PKCE', 'OAuth'];

/** The folder of the generated reference pages. The sentence-length and heading rules do not check them (see STYLE.md). */
export const GENERATED = 'reference/';

/** The terms of art of STYLE.md, each with the forms the rule counts as a use of it. */
export const TERMS: readonly { readonly term: string; readonly forms: string }[] = [
  { term: 'plugin', forms: 'plugins?' },
  { term: 'capability', forms: 'capabilit(?:y|ies)' },
  { term: 'manifest', forms: 'manifests?' },
  { term: 'descriptor', forms: 'descriptors?' },
  { term: 'host API', forms: 'host\\s+APIs?' },
  { term: 'sandbox', forms: 'sandbox(?:es)?' },
  { term: 'trust level', forms: 'trust\\s+levels?' },
  { term: 'entry point', forms: 'entry\\s+points?' },
  { term: 'credit', forms: 'credits?' },
  { term: 'content key', forms: 'content\\s+keys?' },
];

/** The guide every guide page must link to at the first use of a term. */
export const GLOSSARY = 'guides/glossary.md';

export const RULES = ['sentence-length', 'heading-case', 'heading-levels', 'glossary-first-use'] as const;

/** Stands for an inline code span in the flattened text. It counts as one word. */
const CODE = '\u0002';
const CODE_SPAN = /`[^`\n]*`/g;
const LINK = /\[([^\]\n]*)\]\(([^)\s]*)(?:\s+"[^"]*")?\)/g;
const SENTENCE_END = /[.?!]["')\]]*(?=\s|$)/g;
const WORD = /[\p{L}\p{N}\u0002]/u;

export interface Problem {
  readonly line: number;
  readonly rule: (typeof RULES)[number];
  readonly message: string;
}

interface Link {
  /** Offsets in the text the link belongs to. */
  readonly start: number;
  readonly end: number;
  readonly target: string;
}

interface Flat {
  readonly text: string;
  readonly links: readonly Link[];
}

interface Part extends Flat {
  readonly line: number;
  readonly offset: number;
}

interface Block {
  readonly parts: readonly Part[];
  readonly text: string;
  readonly links: readonly Link[];
}

interface Heading {
  readonly line: number;
  readonly level: number;
  readonly text: string;
}

/** Replaces code spans with a counted word and takes links down to their text, recording where each link is. */
export function flatten(raw: string): Flat {
  const text = raw.replace(/<!--.*?-->/g, ' ').replace(CODE_SPAN, ` ${CODE} `);
  let out = '';
  const links: Link[] = [];
  let last = 0;
  for (const match of text.matchAll(LINK)) {
    const at = match.index ?? 0;
    out += text.slice(last, at);
    const start = out.length;
    out += match[1] ?? '';
    links.push({ start, end: out.length, target: match[2] ?? '' });
    last = at + match[0].length;
  }
  out += text.slice(last);
  return { text: out, links };
}

/** The number of words in `text`: tokens with a letter, a digit or a code span. */
export function wordCount(text: string): number {
  return text.split(/\s+/).filter((token) => WORD.test(token)).length;
}

/** The sentences of `text`, split after `.`, `?` or `!` followed by a space or the end. Each starts at its first character. */
export function sentencesOf(text: string): { start: number; text: string }[] {
  const ends: number[] = [];
  for (const match of text.matchAll(SENTENCE_END)) ends.push((match.index ?? 0) + match[0].length);
  ends.push(text.length);
  const out: { start: number; text: string }[] = [];
  let from = 0;
  for (const end of ends) {
    const piece = text.slice(from, end);
    const lead = piece.length - piece.trimStart().length;
    if (wordCount(piece) > 0) out.push({ start: from + lead, text: piece.trim() });
    from = end;
  }
  return out;
}

/** The problem with a heading's text, or undefined. Only the first word and proper names may start with a capital. */
export function headingProblem(text: string): string | undefined {
  let flat = flatten(text).text;
  for (const name of PROPER_NAMES) {
    const escaped = name.replace(/[.*+?^${}()|[\]\\]/g, '\\$&').replace(/ /g, '\\s+');
    flat = flat.replace(new RegExp(`(?<![\\p{L}\\p{N}])${escaped}s?(?![\\p{L}\\p{N}])`, 'gu'), CODE);
  }
  const tokens = flat.split(/\s+/).filter((token) => token !== '');
  const firstIsCode = (tokens[0] ?? '').includes(CODE);
  const words = tokens
    .filter((token) => !token.includes(CODE))
    .flatMap((token) => token.split(/[-\/]/))
    .map((part) => part.replace(/^[^\p{L}]+|[^\p{L}]+$/gu, ''))
    .filter((part) => part !== '');
  const offending: string[] = [];
  words.forEach((word, index) => {
    if (index === 0 && !firstIsCode) {
      if (/^\p{Ll}/u.test(word)) offending.push(word);
      return;
    }
    if (index > 0 && /^\p{Lu}/u.test(word) && word !== 'I' && !/^\p{Lu}{2,}$/u.test(word)) offending.push(word);
  });
  return offending.length === 0
    ? undefined
    : `heading "${text.trim()}" is not in sentence case: capitalize only the first word and proper names (${offending.join(', ')})`;
}

/** The text of the page's prose blocks: paragraphs and list items, each its own block. */
function blocksOf(lines: readonly string[], from: number): { blocks: Block[]; headings: Heading[] } {
  const blocks: Block[] = [];
  const headings: Heading[] = [];
  let current: { line: number; flat: Flat }[] = [];
  let fence: string | undefined;
  const close = (): void => {
    if (current.length === 0) return;
    let offset = 0;
    const parts: Part[] = current.map((entry) => {
      const part: Part = { line: entry.line, offset, text: entry.flat.text, links: entry.flat.links };
      offset += entry.flat.text.length + 1;
      return part;
    });
    const links = parts.flatMap((part) => part.links.map((link) => ({ ...link, start: link.start + part.offset, end: link.end + part.offset })));
    blocks.push({ parts, text: parts.map((part) => part.text).join(' '), links });
    current = [];
  };
  for (let i = from; i < lines.length; i++) {
    const raw = (lines[i] ?? '').replace(/\r$/, '');
    const line = i + 1;
    const mark = /^\s*(`{3,}|~{3,})/.exec(raw)?.[1];
    if (fence !== undefined) {
      if (mark !== undefined && mark[0] === fence[0] && mark.length >= fence.length && raw.trim() === mark) fence = undefined;
      continue;
    }
    if (mark !== undefined) {
      fence = mark;
      close();
      continue;
    }
    const trimmed = raw.trim();
    if (trimmed === '') {
      close();
      continue;
    }
    const heading = /^(#{1,6})\s+(.*?)\s*#*\s*$/.exec(raw);
    if (heading !== null) {
      close();
      headings.push({ line, level: (heading[1] ?? '').length, text: heading[2] ?? '' });
      continue;
    }
    if (trimmed.startsWith('|') || /^<!--.*-->$/.test(trimmed)) {
      close();
      continue;
    }
    const item = /^\s*(?:[-*+]|\d+[.)])\s+(.*)$/.exec(raw);
    if (item !== null) {
      close();
      current.push({ line, flat: flatten(item[1] ?? '') });
    } else {
      current.push({ line, flat: flatten(raw.replace(/^\s*>\s?/, '')) });
    }
  }
  close();
  return { blocks, headings };
}

/** The line of the part that holds `position` in a block. */
function lineAt(block: Block, position: number): number {
  let line = block.parts[0]?.line ?? 1;
  for (const part of block.parts) if (part.offset <= position) line = part.line;
  return line;
}

const quote = (text: string): string => {
  const shown = text.replace(new RegExp(CODE, 'g'), '`…`').replace(/\s+/g, ' ');
  return shown.length > 80 ? `${shown.slice(0, 77)}...` : shown;
};

/** The problems of one page. `label` is the page's path relative to docs/plugins, in posix form. */
export function lintPageSource(label: string, source: string): Problem[] {
  const lines = source.split('\n');
  let from = 0;
  if ((lines[0] ?? '').trim() === '---') {
    const close = lines.indexOf('---', 1);
    if (close > 0) from = close + 1;
  }
  const { blocks, headings } = blocksOf(lines, from);
  const problems: Problem[] = [];
  const generated = label.startsWith(GENERATED);

  for (const block of generated ? [] : blocks) {
    for (const sentence of sentencesOf(block.text)) {
      const words = wordCount(sentence.text);
      if (words > MAX_WORDS) {
        problems.push({
          line: lineAt(block, sentence.start),
          rule: 'sentence-length',
          message: `the sentence has ${words} words, the limit is ${MAX_WORDS}: "${quote(sentence.text)}"`,
        });
      }
    }
  }

  let previous = 0;
  let topLevel = 0;
  for (const heading of generated ? [] : headings) {
    if (heading.level === 1 && ++topLevel > 1) {
      problems.push({ line: heading.line, rule: 'heading-levels', message: 'the page has more than one "#" heading: use "##" for sections' });
    }
    if (heading.level > previous + 1) {
      problems.push({ line: heading.line, rule: 'heading-levels', message: `heading level ${heading.level} follows level ${previous}: do not skip a level` });
    }
    previous = heading.level;
    const problem = headingProblem(heading.text);
    if (problem !== undefined) problems.push({ line: heading.line, rule: 'heading-case', message: problem });
  }

  if (label.startsWith('guides/') && label !== GLOSSARY) {
    const seen = new Set<string>();
    for (const block of blocks) {
      for (const { term, forms } of TERMS) {
        if (seen.has(term)) continue;
        const match = new RegExp(`\\b(?:${forms})\\b`, 'i').exec(block.text);
        if (match === null) continue;
        seen.add(term);
        const at = match.index;
        const linked = block.links.some((link) => link.start <= at && at < link.end && /(?:^|\/)glossary\.md(?:#|$)/.test(link.target));
        if (!linked) {
          problems.push({
            line: lineAt(block, at),
            rule: 'glossary-first-use',
            message: `the first use of "${term}" on this page is not a link to glossary.md`,
          });
        }
      }
    }
  }

  return problems.sort((a, b) => a.line - b.line);
}

/** The Markdown pages under a folder, sorted, skipping fragments (names starting with `_`). */
export function listPages(dir: string): string[] {
  const out: string[] = [];
  for (const entry of readdirSync(dir, { withFileTypes: true }).sort((a, b) => a.name.localeCompare(b.name))) {
    const path = join(dir, entry.name);
    if (entry.isDirectory()) out.push(...listPages(path));
    else if (entry.isFile() && entry.name.endsWith('.md') && !entry.name.startsWith('_')) out.push(path);
  }
  return out;
}

/** Lints every page of a docs folder. Each returned line is one problem in `<page>:<line>: <rule>: <message>` form. */
export function lintStyle(layout: Layout): { pages: number; problems: string[] } {
  const pages = listPages(layout.docsDir);
  const problems = pages.flatMap((file) => {
    const label = labelOf(layout, file);
    return lintPageSource(label, readFileSync(file, 'utf8')).map((p) => `${label}:${p.line}: ${p.rule}: ${p.message}`);
  });
  return { pages: pages.length, problems };
}

type Write = (text: string) => void;

const USAGE = `usage: npm run lint:docs-style -- [--docs <docs/plugins folder>]

Checks the plain-language style rules of docs/plugins/STYLE.md ("Checked rules"): ${RULES.join(', ')}.
Exit codes: 0 ok; 1 problems found; 2 bad arguments.`;

/** Entry of `npm run lint:docs-style`. Returns the process exit code. */
export function runLintStyleCli(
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
  const result = lintStyle(layoutFor(docs));
  if (result.problems.length > 0) {
    stderr(`${result.problems.join('\n')}\n`);
    return 1;
  }
  stdout(`docs style: ${result.pages} pages checked, no problems\n`);
  return 0;
}
