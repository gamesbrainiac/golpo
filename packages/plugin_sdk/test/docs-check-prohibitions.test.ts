import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { checkGuideText, runCheckProhibitionsCli } from '../src/docs/check-prohibitions.js';

const here = dirname(fileURLToPath(import.meta.url));
const realDocs = resolve(here, '../../../docs/plugins');

let scratch: string;
beforeEach(() => {
  scratch = mkdtempSync(join(tmpdir(), 'golpo-docs-prohibitions-'));
});
afterEach(() => {
  rmSync(scratch, { recursive: true, force: true });
});

const ROWS = {
  files: '| The file system | There is no disk. | `host.storage`. |',
  native: '| Native code | Only QuickJS runs. | Plain JavaScript. |',
  network: '| Undeclared network | The allowlist is the user consent. | List the host in `permissions.network`. |',
  evalRow: '| Dynamic code evaluation (`eval`) | It hides code from review. | Write the code out. |',
  timers: '| Timers (`setTimeout`) | A plugin must not outlive its call. | `await` host calls. |',
};

function guide(rows: readonly string[]): string {
  return ['# Security', '', `## What the sandbox forbids`, '', '| Forbidden | Reason | Instead |', '| --- | --- | --- |', ...rows, '', '## Next', ''].join('\n');
}

const good = Object.values(ROWS);

describe('the prohibition check', () => {
  it('passes a table whose rows all have a reason and an alternative', () => {
    expect(checkGuideText(guide(good))).toEqual({ problems: [], rows: 5 });
  });

  it('names a row that has no reason', () => {
    const rows = good.map((row) => (row === ROWS.native ? '| Native code |  | Plain JavaScript. |' : row));
    const { problems } = checkGuideText(guide(rows));
    expect(problems).toEqual(['guides/security.md:8: the row "Native code" has no reason']);
  });

  it('names a row that has no alternative', () => {
    const rows = good.map((row) => (row === ROWS.timers ? '| Timers (`setTimeout`) | It must not outlive its call. | none |' : row));
    const { problems } = checkGuideText(guide(rows));
    expect(problems).toEqual(['guides/security.md:11: the row "Timers (`setTimeout`)" has no alternative']);
  });

  it('fails when a required prohibition has no row', () => {
    const { problems } = checkGuideText(guide(good.filter((row) => row !== ROWS.evalRow)));
    expect(problems).toEqual(['guides/security.md: no row for dynamic code evaluation: the spec requires one']);
  });

  it('fails when the section, the table or a column is missing', () => {
    expect(checkGuideText('# Security\n').problems[0]).toMatch(/no section/);
    expect(checkGuideText('# Security\n\n## What the sandbox forbids\n\nText.\n').problems[0]).toMatch(/no table/);
    expect(checkGuideText('## What the sandbox forbids\n\n| Forbidden | Reason |\n| --- | --- |\n| a | b |\n').problems[0]).toMatch(/needs the columns/);
  });

  it('ignores a table inside a code fence and one in another section', () => {
    const text = ['## Other', '', '| Forbidden | Reason | Instead |', '| --- | --- | --- |', '| x |  |  |', '', ...guide(good).split('\n')].join('\n');
    expect(checkGuideText(text).problems).toEqual([]);
  });
});

describe('the command line', () => {
  function run(docs: string): { code: number; out: string; err: string } {
    let out = '';
    let err = '';
    const code = runCheckProhibitionsCli(['--docs', docs], { docs }, (t) => (out += t), (t) => (err += t));
    return { code, out, err };
  }

  it('exits 1 and names the row when a reason is missing', () => {
    const docs = join(scratch, 'docs', 'plugins');
    mkdirSync(join(docs, 'guides'), { recursive: true });
    writeFileSync(join(docs, 'guides', 'security.md'), guide(good.map((row) => (row === ROWS.files ? '| The file system |  | `host.storage`. |' : row))));
    const result = run(docs);
    expect(result.code).toBe(1);
    expect(result.err).toContain('the row "The file system" has no reason');
  });

  it('exits 1 when the guide is missing', () => {
    expect(run(join(scratch, 'docs', 'plugins')).code).toBe(1);
  });

  it('passes on the real guide', () => {
    const result = run(realDocs);
    expect(result.err).toBe('');
    expect(result.code).toBe(0);
  });

  it('exits 2 for an unknown argument', () => {
    expect(runCheckProhibitionsCli(['--nope'], { docs: scratch }, () => undefined, () => undefined)).toBe(2);
  });
});
