// The shared plumbing of the reference generators (`npm run docs:gen:<page>`): one generated page each, written to
// `docs/plugins/reference/`, with a `--check` mode that fails when the committed page differs from a fresh
// generation. A generator is a function from the repository layout to the page text; everything else (arguments,
// exit codes, drift report, Markdown helpers) lives here so the generators of the other pages reuse it.
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { type Layout, layoutFor } from './paths.js';

/** A problem in the sources of a page (a missing doc comment, an unknown limit): generation stops with exit code 1. */
export class GenError extends Error {}

/** What a reference generator is: its npm script, its page (relative to docs/plugins) and how to make the text. */
export interface Generator {
  /** The npm script that runs it, such as `docs:gen:host`; named in the drift message. */
  readonly script: string;
  /** The page it writes, relative to docs/plugins with posix separators, such as `reference/host-api.md`. */
  readonly page: string;
  /** The page text. Pure: the same sources give the same text. Throws `GenError` for a problem in the sources. */
  readonly generate: (layout: Layout) => string;
}

export interface GenCliDefaults {
  /** The docs source folder used when `--docs` is not given. */
  readonly docs: string;
}

type Write = (text: string) => void;

const usage = (gen: Generator): string => `usage: npm run ${gen.script} -- [--docs <docs/plugins folder>] [--check]

Writes ${gen.page} from the SDK sources (the repository root is <docs>/../..). With --check nothing is
written: the page is generated in memory and compared with the committed file.
Exit codes: 0 written, or identical with --check; 1 the page is out of date (--check) or its sources have
problems; 2 bad arguments.`;

/** The first difference between two texts, as a short report. */
export function diffSummary(committed: string, fresh: string): string {
  const a = committed.split('\n');
  const b = fresh.split('\n');
  let line = 0;
  while (line < a.length && line < b.length && a[line] === b[line]) line++;
  const show = (text: string | undefined): string =>
    text === undefined ? '(end of file)' : JSON.stringify(text.length > 100 ? `${text.slice(0, 100)}...` : text);
  return `first difference at line ${line + 1}: committed ${show(a[line])}, generated ${show(b[line])} (${a.length} committed lines, ${b.length} generated)`;
}

/** Runs one generator from command-line arguments. Returns the process exit code. */
export function runGenCli(
  gen: Generator,
  argv: readonly string[],
  defaults: GenCliDefaults,
  stdout: Write = (text) => process.stdout.write(text),
  stderr: Write = (text) => process.stderr.write(text),
): number {
  let docs = defaults.docs;
  let check = false;
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i] ?? '';
    if (arg === '--help' || arg === '-h') {
      stdout(`${usage(gen)}\n`);
      return 0;
    }
    if (arg === '--check') {
      check = true;
    } else if (arg === '--docs' || arg.startsWith('--docs=')) {
      const value = arg.startsWith('--docs=') ? arg.slice(7) : argv[++i];
      if (value === undefined || value === '') {
        stderr('--docs needs a folder\n');
        return 2;
      }
      docs = resolve(value);
    } else {
      stderr(`unknown argument: ${arg}\n${usage(gen)}\n`);
      return 2;
    }
  }

  const layout = layoutFor(docs);
  let text: string;
  try {
    text = gen.generate(layout);
  } catch (error) {
    if (error instanceof GenError) {
      stderr(`${gen.page}: ${error.message}\n`);
      return 1;
    }
    throw error;
  }
  const file = join(layout.docsDir, gen.page);
  if (check) {
    if (!existsSync(file)) {
      stderr(`${gen.page}: the generated page is missing; run npm run ${gen.script}\n`);
      return 1;
    }
    const committed = readFileSync(file, 'utf8');
    if (committed !== text) {
      stderr(`${gen.page}: generated content is out of date; run npm run ${gen.script}\n  ${diffSummary(committed, text)}\n`);
      return 1;
    }
    stdout(`${gen.page}: up to date\n`);
    return 0;
  }
  mkdirSync(dirname(file), { recursive: true });
  writeFileSync(file, text);
  stdout(`wrote ${gen.page}\n`);
  return 0;
}

// ---------------------------------------------------------------------------
// Markdown helpers. All of them are pure and keep the output deterministic.

/** The front matter of a page: the title and the host API version it targets. */
export function frontMatter(title: string, targets: string): string {
  return `---\ntitle: ${title}\ntargets: "${targets}"\n---`;
}

/** The notice every generated page carries under its title. */
export function generatedNotice(source: string, script: string): string {
  return `> This page is generated from \`${source}\` by \`npm run ${script}\`. Do not edit it by hand: change the source and run the command again.`;
}

/** Inline code. Text with a backtick goes in a double-backtick span. */
export function code(text: string): string {
  return text.includes('`') ? `\`\` ${text} \`\`` : `\`${text}\``;
}

/** A fenced block of the given language and mark, such as `ts illustrative`. */
export function fence(info: string, lines: readonly string[]): string {
  return `\`\`\`${info}\n${lines.join('\n')}\n\`\`\``;
}

/** One table cell: a single line, with `|` escaped. */
export function cell(text: string): string {
  return text.replace(/\s+/g, ' ').trim().replace(/\|/g, '\\|');
}

export function table(header: readonly string[], rows: readonly (readonly string[])[]): string {
  const line = (cells: readonly string[]): string => `| ${cells.map(cell).join(' | ')} |`;
  return [line(header), line(header.map(() => '---')), ...rows.map(line)].join('\n');
}

/** Joins blocks with one blank line and ends the page with one newline. */
export function page(blocks: readonly string[]): string {
  return `${blocks.filter((block) => block !== '').join('\n\n')}\n`;
}

/** The id the docs build gives a heading (see `slugOf` in markdown.ts), for links within a page. */
export function anchor(headingText: string): string {
  return (
    headingText
      .normalize('NFKD')
      .toLowerCase()
      .replace(/[^\p{L}\p{N}\s-]/gu, '')
      .trim()
      .replace(/\s+/g, '-') || 'section'
  );
}
