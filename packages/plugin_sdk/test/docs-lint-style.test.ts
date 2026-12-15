import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { flatten, headingProblem, lintPageSource, lintStyle, runLintStyleCli, sentencesOf, wordCount } from '../src/docs/lint-style.js';
import { layoutFor } from '../src/docs/paths.js';

const here = dirname(fileURLToPath(import.meta.url));
const realDocs = resolve(here, '..', '..', '..', 'docs', 'plugins');

const LONG = `${'This sentence keeps going and going '.repeat(4)}until it ends.`;

const GOOD = [
  '---',
  'title: Search',
  'targets: "1.0"',
  '---',
  '',
  '# Search',
  '',
  'A [plugin](glossary.md#plugin) answers searches. You declare the [capability](glossary.md#capability) `search` in the [manifest](glossary.md#manifest).',
  '',
  '## Results',
  '',
  '- Each result has a title. The host shows it.',
  '',
  '```ts run entry=search',
  'export const x = 1; This code has many words in a row that would be far too long for prose, but a fence is never checked at all.',
  '```',
  '',
  '| Column | Words |',
  '| --- | --- |',
  '| one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen twenty twenty-one twenty-two twenty-three twenty-four twenty-five twenty-six | x |',
].join('\n');

let scratch: string;

beforeEach(() => {
  scratch = mkdtempSync(join(tmpdir(), 'golpo-docs-style-ref-722-'));
});

afterEach(() => {
  rmSync(scratch, { recursive: true, force: true });
});

function docsWith(name: string, pages: Record<string, string>): string {
  const docs = join(scratch, name, 'docs', 'plugins');
  for (const [rel, text] of Object.entries(pages)) {
    mkdirSync(dirname(join(docs, rel)), { recursive: true });
    writeFileSync(join(docs, rel), text);
  }
  return docs;
}

describe('the plain-language style lint', () => {
  it('fails an over-long sentence, naming the rule and the line', () => {
    const problems = lintPageSource('guides/long.md', `---\ntitle: Long\n---\n\n# Long\n\nFirst line.\n${LONG}\n`);
    expect(problems).toHaveLength(1);
    expect(problems[0]).toMatchObject({ line: 8, rule: 'sentence-length' });
    expect(problems[0]?.message).toMatch(/has 27 words, the limit is 25/);
  });

  it('counts a code span as one word and skips code, tables and headings', () => {
    expect(wordCount(flatten('`a b c d e f g h i j k l m n o p q r s t u v w x y z` ok').text)).toBe(2);
    expect(lintPageSource('guides/code.md', `# Code\n\n${'word '.repeat(30)}\n\n\`\`\`text\n${'word '.repeat(40)}\n\`\`\`\n`)).toHaveLength(1);
    expect(lintPageSource('guides/code.md', `# Code\n\n| a | ${'word '.repeat(40)}|\n`)).toEqual([]);
  });

  it('splits sentences after a full stop, question mark or exclamation mark', () => {
    expect(sentencesOf('One. Two? Three! Four').map((s) => s.text)).toEqual(['One.', 'Two?', 'Three!', 'Four']);
    expect(sentencesOf('Version 1.0 is out').map((s) => s.text)).toEqual(['Version 1.0 is out']);
  });

  it('fails a guide whose first use of a term is not a link to the glossary', () => {
    const problems = lintPageSource('guides/missing.md', '# Missing\n\nA plugin has a manifest.\n');
    expect(problems.map((p) => [p.line, p.rule])).toEqual([
      [3, 'glossary-first-use'],
      [3, 'glossary-first-use'],
    ]);
    expect(problems[0]?.message).toMatch(/first use of "plugin" .* not a link to glossary\.md/);
  });

  it('counts a term in a heading, code or table as no use, and a later link as the first use', () => {
    const page = [
      '# Plugin',
      '',
      '## Manifest',
      '',
      'Use `plugin` in code. Read the table.',
      '',
      '| Term | Meaning |',
      '| --- | --- |',
      '| plugin | a package |',
      '',
      'The first real [plugin](glossary.md#plugin) is linked.',
      '',
      'Later the plugin is named again, and the [manifest](glossary.md#manifest) too.',
    ].join('\n');
    expect(lintPageSource('guides/terms.md', page)).toEqual([]);
  });

  it('does not check the glossary itself, or pages outside guides', () => {
    expect(lintPageSource('guides/glossary.md', '# Glossary\n\nA plugin is a package.\n')).toEqual([]);
    expect(lintPageSource('README.md', '# Home\n\nA plugin is a package.\n')).toEqual([]);
  });

  it('fails a heading that is not in sentence case, or a level that is skipped', () => {
    expect(headingProblem('Writing Style for Plugins')).toMatch(/not in sentence case/);
    expect(headingProblem('Use the `host.fetch` call on Golpo')).toBeUndefined();
    expect(headingProblem('Where can I read more?')).toBeUndefined();
    const problems = lintPageSource('README.md', '# One\n\n## Two\n\n#### Four\n\n# Again\n');
    expect(problems.map((p) => p.rule)).toEqual(['heading-levels', 'heading-levels']);
  });

  it('passes a correct page', () => {
    expect(lintPageSource('guides/good.md', GOOD)).toEqual([]);
  });

  it('passes the real docs, with the generated reference pages excluded', () => {
    expect(lintStyle(layoutFor(realDocs)).problems).toEqual([]);
  });

  it('exits 1 on a failing folder and 0 on a good one', () => {
    const out: string[] = [];
    const err: string[] = [];
    const write = (sink: string[]) => (text: string) => void sink.push(text);
    const bad = docsWith('bad', { 'guides/bad.md': `# Bad\n\n${LONG}\n` });
    expect(runLintStyleCli(['--docs', bad], { docs: realDocs }, write(out), write(err))).toBe(1);
    expect(err.join('')).toMatch(/guides\/bad\.md:3: sentence-length:/);
    const good = docsWith('good', { 'guides/good.md': GOOD, 'guides/glossary.md': '# Glossary\n' });
    expect(runLintStyleCli(['--docs', good], { docs: realDocs }, write(out), write(err))).toBe(0);
    expect(out.join('')).toContain('2 pages checked, no problems');
    expect(runLintStyleCli(['--nope'], { docs: realDocs }, write(out), write(err))).toBe(2);
  });
});
