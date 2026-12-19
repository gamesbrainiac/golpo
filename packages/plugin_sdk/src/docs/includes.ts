import { existsSync, readFileSync, statSync } from 'node:fs';
import { dirname, extname, isAbsolute, resolve } from 'node:path';
import type { Diagnostics } from './diagnostics.js';
import { type Layout, isInside, labelOf } from './paths.js';

/** One line of a page after its includes are expanded, with the file and line it came from. */
export interface SourceLine {
  readonly text: string;
  /** Diagnostic name of the file (relative to docs/plugins for pages). */
  readonly label: string;
  /** Absolute path of that file. */
  readonly abs: string;
  /** 1-based line number in that file. */
  readonly line: number;
  /** Only on the opening fence of an included code file: the folder of that file, where its relative imports resolve. */
  readonly codeDir?: string;
}

/** A Markdown file being expanded: a page, or a Markdown file included by a page. */
export interface SourceFile {
  readonly label: string;
  readonly abs: string;
  readonly lines: readonly string[];
}

const DIRECTIVE = /^<!--\s*include:\s*(\S+?)(?:\s+(.+?))?\s*-->$/;
const INCLUDE_WORD = /<!--\s*include:/;
const FENCE_OPEN = /^ {0,3}(`{3,}|~{3,})/;

/** Splits file text into lines, dropping the newline that ends the file. */
export function splitLines(content: string): string[] {
  const normalised = content.replace(/\r\n?/g, '\n');
  return (normalised.endsWith('\n') ? normalised.slice(0, -1) : normalised).split('\n');
}

/**
 * Expands the include directives of a Markdown file. A directive is a line of its own, `<!-- include: path -->`,
 * outside fenced blocks. A code file becomes a fenced code block; a Markdown file is spliced in as Markdown and
 * its own includes are expanded. `chain` lists the files being expanded, the file itself last, to find cycles.
 */
export function expandIncludes(file: SourceFile, layout: Layout, diag: Diagnostics, chain: readonly string[]): SourceLine[] {
  const out: SourceLine[] = [];
  let openFence: string | undefined;
  file.lines.forEach((text, index) => {
    const here = { label: file.label, abs: file.abs, line: index + 1 };
    if (openFence !== undefined) {
      out.push({ text, ...here });
      if (closesFence(text, openFence)) openFence = undefined;
      return;
    }
    const fence = FENCE_OPEN.exec(text)?.[1];
    if (fence !== undefined) {
      openFence = fence;
      out.push({ text, ...here });
      return;
    }
    if (!INCLUDE_WORD.test(text)) {
      out.push({ text, ...here });
      return;
    }
    const directive = DIRECTIVE.exec(text.trim());
    if (!directive) {
      diag.add(file.label, index + 1, 'include directive must be alone on its line: <!-- include: path -->');
      return;
    }
    out.push(...includeLines(directive[1] ?? '', directive[2], file, index + 1, layout, diag, chain));
  });
  return out;
}

function closesFence(text: string, open: string): boolean {
  const trimmed = text.trim();
  return trimmed.length >= open.length && [...trimmed].every((ch) => ch === open[0]);
}

function includeLines(
  path: string,
  marks: string | undefined,
  from: SourceFile,
  line: number,
  layout: Layout,
  diag: Diagnostics,
  chain: readonly string[],
): SourceLine[] {
  const fail = (reason: string): SourceLine[] => {
    diag.add(from.label, line, `include "${path}" ${reason}`);
    return [];
  };
  if (isAbsolute(path)) return fail('must be a relative path');
  const target = resolve(dirname(from.abs), path);
  if (!isInside(layout.repoRoot, target)) return fail('escapes the repository root');
  if (!existsSync(target)) return fail(`not found: no file ${labelOf(layout, target)}`);
  if (!statSync(target).isFile()) return fail(`is not a file: ${labelOf(layout, target)}`);
  if (chain.includes(target)) {
    const cycle = [...chain.slice(chain.indexOf(target)), target].map((file) => labelOf(layout, file));
    return fail(`makes an include cycle: ${cycle.join(' -> ')}`);
  }
  const label = labelOf(layout, target);
  const content = readFileSync(target, 'utf8');
  if (extname(target).toLowerCase() === '.md') {
    if (marks !== undefined) return fail('is a Markdown file: a sample mark only applies to a code file');
    return expandIncludes({ label, abs: target, lines: splitLines(content) }, layout, diag, [...chain, target]);
  }
  return codeLines(content, target, label, from, line, marks);
}

/**
 * A code file as a fenced block. The words after the path in the directive (`<!-- include: a.ts run entry=search -->`)
 * follow the language in the info string: they are the sample mark and its attributes. The fence is longer than any backtick run in the code, so the code cannot close it. */
function codeLines(content: string, target: string, label: string, from: SourceFile, line: number, marks: string | undefined): SourceLine[] {
  const longest = Math.max(0, ...[...content.matchAll(/`+/g)].map((run) => run[0].length));
  const fence = '`'.repeat(Math.max(3, longest + 1));
  const ext = extname(target).slice(1).toLowerCase();
  const lang = /^[a-z0-9]+$/.test(ext) ? ext : 'text';
  const at = { label: from.label, abs: from.abs, line };
  const body = splitLines(content).map((text, index) => ({ text, label, abs: target, line: index + 1 }));
  return [{ text: `${fence}${lang}${marks === undefined ? '' : ` ${marks}`}`, ...at, codeDir: dirname(target) }, ...body, { text: fence, ...at }];
}
