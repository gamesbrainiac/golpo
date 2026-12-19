import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import {
  GUIDES,
  REQUIRED_SECTIONS,
  checkGuideStructure,
  includesSourceOf,
  missingSections,
  runCheckGuideStructureCli,
  sectionTitles,
} from '../src/docs/check-guide-structure.js';
import { layoutFor } from '../src/docs/paths.js';

const here = dirname(fileURLToPath(import.meta.url));
const realDocs = resolve(here, '..', '..', '..', 'docs', 'plugins');

const GOOD = [
  '# Search guide',
  '',
  '## When to use search',
  '',
  '## The entry-point contract',
  '',
  '## Worked example',
  '',
  '## Error handling',
  '',
  '## Testing with the harness',
  '',
  '## Common mistakes',
  '',
].join('\n');

let scratch: string;
beforeEach(() => {
  scratch = mkdtempSync(join(tmpdir(), 'golpo-docs-guide-structure-ref-705-'));
});
afterEach(() => {
  rmSync(scratch, { recursive: true, force: true });
});

function docsWith(guides: Record<string, string>): string {
  const docs = join(scratch, 'docs', 'plugins');
  mkdirSync(join(docs, 'guides'), { recursive: true });
  for (const [name, source] of Object.entries(guides)) writeFileSync(join(docs, 'guides', `${name}.md`), source);
  return docs;
}

describe('the capability guide structure check', () => {
  it('lists the six guides and the six sections of the spec', () => {
    expect(GUIDES).toEqual(['search', 'source', 'account', 'metadata', 'progress-sync', 'texts']);
    expect(REQUIRED_SECTIONS.map((s) => s.name)).toEqual(['when to use it', 'entry-point contract', 'worked example', 'error handling', 'testing', 'common mistakes']);
  });

  it('passes a guide that has every section, whatever the rest of each heading says', () => {
    expect(missingSections(GOOD)).toEqual([]);
    expect(checkGuideStructure(layoutFor(docsWith({ search: GOOD }))).problems).toEqual([]);
  });

  it('fails a guide with no common-mistakes section, naming the guide and the section', () => {
    const bad = GOOD.replace('## Common mistakes\n', '');
    const result = checkGuideStructure(layoutFor(docsWith({ search: bad })));
    expect(result.checked).toEqual(['guides/search.md']);
    expect(result.problems).toEqual(['guides/search.md: no "common mistakes" section (a "##" heading that starts with "common mistakes")']);
  });

  it('names every missing section, in the order of the spec', () => {
    expect(missingSections('# Page\n\n## Testing\n')).toEqual(['when to use it', 'entry-point contract', 'worked example', 'error handling', 'common mistakes']);
  });

  it('counts only headings of level two outside code fences', () => {
    const source = ['# A', '', '### Common mistakes', '', '```md', '## Common mistakes', '```', '', '## `Testing` tips'].join('\n');
    expect(sectionTitles(source)).toEqual(['Testing tips']);
    expect(missingSections(source)).toContain('common mistakes');
  });

  it('skips a guide that does not exist and checks only the guides asked for', () => {
    expect(checkGuideStructure(layoutFor(docsWith({}))).checked).toEqual([]);
    const docs = docsWith({ search: GOOD, source: '# Source\n' });
    const layout = layoutFor(docs);
    expect(checkGuideStructure(layout).checked).toEqual(['guides/search.md', 'guides/source.md']);
    expect(checkGuideStructure(layout, ['guides/search']).problems).toEqual([]);
    expect(checkGuideStructure(layout, ['guides/source.md']).problems).toHaveLength(6);
  });

  it('requires the texts guide to include the Gutenberg plugin source by path (REF-710)', () => {
    const include = '<!-- include: ../../../plugins/org.golpo.gutenberg/src/index.ts typecheck -->';
    const withInclude = `${GOOD}\n${include}\n`;
    expect(checkGuideStructure(layoutFor(docsWith({ texts: withInclude }))).problems).toEqual([]);
    const copied = checkGuideStructure(layoutFor(docsWith({ texts: GOOD }))).problems;
    expect(copied).toEqual(['guides/texts.md: the worked example does not include the source of plugins/org.golpo.gutenberg (an "<!-- include: ... plugins/org.golpo.gutenberg/src/... -->" line)']);
    const fenced = `${GOOD}\n\`\`\`text\n${include}\n\`\`\`\n`;
    expect(includesSourceOf(fenced, 'plugins/org.golpo.gutenberg/src/')).toBe(false);
  });

  it('has an entry that exits 0, 1 or 2', () => {
    const out: string[] = [];
    const err: string[] = [];
    const run = (...argv: string[]) => runCheckGuideStructureCli(argv, { docs: realDocs }, (t) => out.push(t), (t) => err.push(t));
    expect(run('--docs', docsWith({ search: GOOD }))).toBe(0);
    expect(out.join('')).toContain('guides/search.md');
    expect(run('--docs', docsWith({ search: '# Search\n' }))).toBe(1);
    expect(err.join('')).toContain('guides/search.md: no "when to use it" section');
    expect(run('--nope')).toBe(2);
    expect(run('--help')).toBe(0);
  });

  it('accepts the capability guides of the real docs folder', () => {
    const result = checkGuideStructure(layoutFor(realDocs));
    expect(result.problems).toEqual([]);
    expect(result.checked).toContain('guides/search.md');
  });
});
