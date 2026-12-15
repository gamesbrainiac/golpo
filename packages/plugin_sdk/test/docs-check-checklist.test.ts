import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { GUIDE, checkChecklist, checkChecklistSource, checklistItems, namesProof, runCheckChecklistCli } from '../src/docs/check-checklist.js';
import { layoutFor } from '../src/docs/paths.js';

const here = dirname(fileURLToPath(import.meta.url));
const realDocs = resolve(here, '..', '..', '..', 'docs', 'plugins');

const GOOD = [
  '# Page',
  '',
  '## Review checklist',
  '',
  '- The manifest is valid. Proof: `golpo-plugin validate` exits 0.',
  '- The bundle is current. Proof: `golpo-plugin build` says the manifest is up to date.',
  '- The package is signed. Proof: `golpo-plugin verify out.golpo`',
  '  prints the key id.',
  '- The key is not committed. Proof: `git ls-files "*.key"` prints nothing.',
  '- The tests pass. Proof: `npm test` exits 0.',
  '',
  '## After the checklist',
  '',
  '- This list is not part of the checklist and names nothing.',
].join('\n');

let scratch: string;

beforeEach(() => {
  scratch = mkdtempSync(join(tmpdir(), 'golpo-docs-checklist-ref-718-'));
});

afterEach(() => {
  rmSync(scratch, { recursive: true, force: true });
});

function docsWith(source: string): string {
  const docs = join(scratch, 'docs', 'plugins');
  mkdirSync(join(docs, 'guides'), { recursive: true });
  writeFileSync(join(docs, GUIDE), source);
  return docs;
}

describe('the review checklist check', () => {
  it('passes a checklist whose every item names a command', () => {
    expect(checkChecklistSource(GOOD)).toEqual([]);
    expect(checklistItems(GOOD).items).toHaveLength(5);
  });

  it('fails an item that names no command, naming the line', () => {
    const bad = GOOD.replace('- The tests pass. Proof: `npm test` exits 0.', '- The tests pass. Proof: they pass on my machine.');
    const problems = checkChecklistSource(bad);
    expect(problems).toHaveLength(1);
    expect(problems[0]).toMatch(/^guides\/publishing\.md:10: a checklist item names no command or check/);
  });

  it('fails an item that has a code span but no Proof', () => {
    expect(namesProof('The manifest is valid, see `golpo-plugin validate`.')).toBe(false);
    expect(namesProof('Proof: `golpo-plugin validate` exits 0.')).toBe(true);
  });

  it('fails a code span that is not a command', () => {
    expect(namesProof('The id is right. Proof: `org.example.books` appears in the manifest.')).toBe(false);
  });

  it('fails a checklist that is too short or missing', () => {
    expect(checkChecklistSource('# Page\n\n## Review checklist\n\n- One. Proof: `npm test`\n')[0]).toMatch(/has 1 items, at least 5/);
    expect(checkChecklistSource('# Page\n\n## Something else\n')[0]).toMatch(/no "## Review checklist" section/);
  });

  it('ignores a checklist heading inside a code fence', () => {
    const fenced = ['# Page', '', '```md', '## Review checklist', '- one `npm test`', '```'].join('\n');
    expect(checklistItems(fenced).found).toBe(false);
  });

  it('exits 1 on a failing guide and 0 on a good one', () => {
    const out: string[] = [];
    const err: string[] = [];
    const write = (sink: string[]) => (text: string) => void sink.push(text);
    const bad = docsWith(GOOD.replace('`npm test`', 'nothing'));
    expect(runCheckChecklistCli(['--docs', bad], { docs: realDocs }, write(out), write(err))).toBe(1);
    expect(err.join('')).toContain('names no command or check');
    const good = docsWith(GOOD);
    expect(runCheckChecklistCli(['--docs', good], { docs: realDocs }, write(out), write(err))).toBe(0);
    expect(out.join('')).toContain('all 5 checklist items');
    expect(runCheckChecklistCli(['--nope'], { docs: realDocs }, write(out), write(err))).toBe(2);
  });

  it('reports a missing guide', () => {
    const result = checkChecklist(layoutFor(join(scratch, 'empty', 'docs', 'plugins')));
    expect(result.present).toBe(false);
    expect(result.problems[0]).toMatch(/does not exist/);
  });

  it('passes on the real publishing guide', () => {
    expect(checkChecklist(layoutFor(realDocs)).problems).toEqual([]);
  });
});
