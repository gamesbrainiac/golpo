import { cpSync, mkdtempSync, readFileSync, rmSync, symlinkSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { findMissing, inlineCodeSpans, inventory, runCheckCoverageCli } from '../src/docs/check-coverage.js';
import { layoutFor } from '../src/docs/paths.js';

const here = dirname(fileURLToPath(import.meta.url));
const realRepo = resolve(here, '../../..');

let scratch: string;
beforeEach(() => {
  scratch = mkdtempSync(join(tmpdir(), 'golpo-docs-coverage-test-'));
});
afterEach(() => {
  rmSync(scratch, { recursive: true, force: true });
});

/** A repository-shaped folder: a copy of docs/plugins, and the real packages by link, so the sources are the real ones. */
function copyOfDocs(): string {
  cpSync(join(realRepo, 'docs/plugins'), join(scratch, 'docs/plugins'), { recursive: true });
  symlinkSync(join(realRepo, 'packages'), join(scratch, 'packages'));
  symlinkSync(join(realRepo, 'plugins'), join(scratch, 'plugins')); // the texts guide includes the Gutenberg plugin's source
  return join(scratch, 'docs/plugins');
}

function run(docs: string): { code: number; out: string; err: string } {
  let out = '';
  let err = '';
  const code = runCheckCoverageCli(['--docs', docs], { docs }, (t) => (out += t), (t) => (err += t));
  return { code, out, err };
}

describe('inlineCodeSpans', () => {
  it('reads inline code, decodes entities, and ignores code blocks', () => {
    const html = '<p><code>host.fetch</code> <code>a &lt; b</code></p><pre><code>host.hidden</code></pre>';
    expect([...inlineCodeSpans(html)].sort()).toEqual(['a < b', 'host.fetch']);
  });
});

describe('inventory', () => {
  it('lists every kind from the sources', () => {
    const items = inventory(layoutFor(join(realRepo, 'docs/plugins')));
    const kinds = new Set(items.map((item) => item.kind));
    expect([...kinds].sort()).toEqual(['entry point', 'error code', 'error reason', 'host function', 'manifest field', 'validation code']);
    expect(items).toContainEqual({ kind: 'host function', name: 'host.storage.get', source: 'packages/plugin_sdk/types/host.d.ts' });
    expect(items.some((item) => item.kind === 'manifest field' && item.name === 'permissions.network')).toBe(true);
  });
});

describe('findMissing', () => {
  it('names an item that no page has as an inline code span', () => {
    const items = [
      { kind: 'host function', name: 'host.a', source: 's' },
      { kind: 'host function', name: 'host.b', source: 's' },
    ] as const;
    const pages = new Map([['p.html', '<code>host.a</code> <code>host.b(x)</code>']]);
    expect(findMissing(items, pages).map((item) => item.name)).toEqual(['host.b']);
  });
});

describe('the coverage check', () => {
  it('passes on the real docs and prints the counts', () => {
    const { code, out, err } = run(join(realRepo, 'docs/plugins'));
    expect(err).toBe('');
    expect(code).toBe(0);
    expect(out).toMatch(/\d+ host functions, \d+ entry points, \d+ manifest fields, \d+ error codes, \d+ error reasons, \d+ validation codes/);
  }, 120_000);

  it('fails naming a host function whose mentions were removed from the docs', () => {
    const docs = copyOfDocs();
    for (const page of ['reference/host-api.md']) {
      const file = join(docs, page);
      writeFileSync(file, readFileSync(file, 'utf8').replaceAll('host.storage.get', 'host.storage.fetchIt'));
    }
    const { code, err } = run(docs);
    expect(code).toBe(1);
    expect(err).toContain('host function `host.storage.get` is not documented (from packages/plugin_sdk/types/host.d.ts)');
  }, 120_000);

  it('rejects an unknown argument', () => {
    expect(runCheckCoverageCli(['--nope'], { docs: 'x' }, () => undefined, () => undefined)).toBe(2);
  });
});
