// The commands of the search plugin walkthrough (`WALKTHROUGH.md`). The walkthrough runner (`npm run test:walkthrough`)
// and the docs checks read the commands from the document, so the document is the only copy of them.
//
// A command is a line of a fenced block whose info string is exactly `sh`. Blank lines and lines that start with `#`
// are not commands. A line that ends with a backslash is refused: each command is one line.

export interface WalkthroughCommand {
  /** The 1-based line of the command in the Markdown file. */
  readonly line: number;
  readonly text: string;
}

export function extractWalkthroughCommands(markdown: string): WalkthroughCommand[] {
  const commands: WalkthroughCommand[] = [];
  let open: { readonly marker: string; readonly shell: boolean } | undefined;
  markdown.split('\n').forEach((raw, index) => {
    const fence = /^\s*(`{3,}|~{3,})(.*)$/.exec(raw);
    if (open === undefined) {
      if (fence !== null) open = { marker: fence[1] ?? '', shell: (fence[2] ?? '').trim() === 'sh' };
      return;
    }
    const closing = raw.trim();
    if (/^(`{3,}|~{3,})$/.test(closing) && closing.startsWith(open.marker[0] ?? '') && closing.length >= open.marker.length) {
      open = undefined;
      return;
    }
    if (!open.shell) return;
    const text = raw.trim();
    if (text === '' || text.startsWith('#')) return;
    if (text.endsWith('\\')) throw new Error(`WALKTHROUGH.md:${index + 1}: a command must fit on one line (no trailing backslash)`);
    commands.push({ line: index + 1, text });
  });
  return commands;
}

// ---------------------------------------------------------------------------------------------------------------------
// The getting-started tutorial (`docs/plugins/guides/getting-started.md`, REF-704), run by the same runner.
//
// A step is a fenced block marked `sh run`: each of its lines is a command (blank lines and `#` lines are skipped; a
// line may not end with a backslash). The block that follows it directly, with only blank lines between, and marked
// `text output` holds the output the step prints (stdout and stderr together). A step with no such block must print
// nothing. A `text output` block that does not follow a `sh run` block is an error.

export interface TutorialStep {
  /** The 1-based number of the step in the page, in the order of its `sh run` blocks. */
  readonly number: number;
  readonly commands: readonly WalkthroughCommand[];
  /** The lines of the `text output` block, or an empty list when the step has none. */
  readonly expected: readonly string[];
  /** The 1-based line of the step's `sh run` fence. */
  readonly line: number;
}

interface Fence {
  readonly info: string;
  readonly line: number;
  readonly body: readonly { readonly line: number; readonly text: string }[];
  readonly end: number;
}

function fencedBlocks(markdown: string): Fence[] {
  const lines = markdown.split('\n');
  const blocks: Fence[] = [];
  for (let i = 0; i < lines.length; i++) {
    const open = /^\s*(`{3,}|~{3,})(.*)$/.exec(lines[i] ?? '');
    if (open === null) continue;
    const marker = open[1] ?? '';
    const body: { line: number; text: string }[] = [];
    let j = i + 1;
    for (; j < lines.length; j++) {
      const text = (lines[j] ?? '').trim();
      if (/^(`{3,}|~{3,})$/.test(text) && text.startsWith(marker[0] ?? '') && text.length >= marker.length) break;
      body.push({ line: j + 1, text: lines[j] ?? '' });
    }
    blocks.push({ info: (open[2] ?? '').trim().replace(/\s+/g, ' '), line: i + 1, body, end: j });
    i = j;
  }
  return blocks;
}

export function extractTutorialSteps(markdown: string): TutorialStep[] {
  const lines = markdown.split('\n');
  const blocks = fencedBlocks(markdown);
  const steps: TutorialStep[] = [];
  blocks.forEach((block, index) => {
    if (block.info === 'text output') {
      const previous = blocks[index - 1];
      const between = previous === undefined ? ['x'] : lines.slice(previous.end + 1, block.line - 1).filter((l) => l.trim() !== '');
      if (previous?.info !== 'sh run' || between.length > 0) {
        throw new Error(`line ${block.line}: a \`text output\` block must directly follow a \`sh run\` block`);
      }
      return;
    }
    if (block.info !== 'sh run') return;
    const commands: WalkthroughCommand[] = [];
    for (const { line, text: raw } of block.body) {
      const text = raw.trim();
      if (text === '' || text.startsWith('#')) continue;
      if (text.endsWith('\\')) throw new Error(`line ${line}: a command must fit on one line (no trailing backslash)`);
      commands.push({ line, text });
    }
    const next = blocks[index + 1];
    const between = next === undefined ? ['x'] : lines.slice(block.end + 1, next.line - 1).filter((l) => l.trim() !== '');
    const expected = next?.info === 'text output' && between.length === 0 ? next.body.map((b) => b.text) : [];
    steps.push({ number: steps.length + 1, commands, expected, line: block.line });
  });
  return steps;
}

const PLACEHOLDER = /\{\{[^{}\n]+\}\}/;

/** The line as a regular expression: its text exactly, with each `{{name}}` matching one or more characters of the line. */
function expectedPattern(line: string): RegExp {
  const parts = line.split(/(\{\{[^{}\n]+\}\})/);
  const source = parts.map((part) => (PLACEHOLDER.test(part) ? '.+?' : part.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'))).join('');
  return new RegExp(`^${source}$`);
}

const clean = (lines: readonly string[]): string[] => {
  const out = lines.map((l) => l.replace(/\s+$/, ''));
  while (out.length > 0 && out[out.length - 1] === '') out.pop();
  while (out.length > 0 && out[0] === '') out.shift();
  return out;
};

/**
 * Compares the output a command printed with the output the page shows. The match is exact line by line after the
 * runner replaced the working folder with `<work>`, removed trailing white space from every line and dropped blank lines
 * at both ends. A line of the page may hold `{{name}}` for a value that differs on every run (a key id, a time): it matches
 * one or more characters. Returns `undefined` when they match, or a message that names the first difference.
 */
export function compareTutorialOutput(expected: readonly string[], actual: string): string | undefined {
  const want = clean(expected);
  const got = clean(actual.split('\n'));
  for (let i = 0; i < Math.max(want.length, got.length); i++) {
    const w = want[i];
    const g = got[i];
    if (w === undefined) return `output line ${i + 1}: the page shows no such line, the command printed: ${g}`;
    if (g === undefined) return `output line ${i + 1}: the page shows "${w}", the command printed nothing more`;
    if (!expectedPattern(w).test(g)) return `output line ${i + 1}: the page shows "${w}", the command printed "${g}"`;
  }
  return undefined;
}
