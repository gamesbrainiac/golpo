import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { GenError } from '../src/docs/gen-core.js';
import { generateManifestPage } from '../src/docs/gen-manifest.js';
import { runDocsGenManifestCli } from '../src/docs/gen-manifest-cli.js';
import { layoutFor } from '../src/docs/paths.js';

const sdkDir = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const realDocs = join(sdkDir, '../../docs/plugins');
const PAGE = 'reference/manifest.md';

let scratch: string;
beforeEach(() => {
  scratch = mkdtempSync(join(tmpdir(), 'golpo-docs-gen-manifest-'));
});
afterEach(() => {
  rmSync(scratch, { recursive: true, force: true });
});

/** A repository in a temporary folder with a copy of the schema; `edit` changes the schema text. */
function repo(edit: (schema: string) => string = (s) => s): string {
  const docs = join(scratch, 'docs', 'plugins');
  mkdirSync(join(docs, 'reference'), { recursive: true });
  mkdirSync(join(scratch, 'packages', 'plugin_sdk', 'schema'), { recursive: true });
  const text = readFileSync(join(sdkDir, 'schema', 'manifest.schema.json'), 'utf8');
  writeFileSync(join(scratch, 'packages', 'plugin_sdk', 'schema', 'manifest.schema.json'), edit(text));
  return docs;
}

describe('manifest reference generator', () => {
  it('the committed page is what the schema generates', () => {
    expect(readFileSync(join(realDocs, PAGE), 'utf8')).toBe(generateManifestPage(layoutFor(realDocs)));
  });

  it('writes the page, then --check passes, then a hand edit fails it', () => {
    const docs = repo();
    const out: string[] = [];
    const err: string[] = [];
    const run = (...argv: string[]): number => runDocsGenManifestCli(['--docs', docs, ...argv], { docs }, (t) => out.push(t), (t) => err.push(t));
    expect(run()).toBe(0);
    expect(run('--check')).toBe(0);
    const file = join(docs, PAGE);
    writeFileSync(file, `${readFileSync(file, 'utf8')}\nedited\n`);
    expect(run('--check')).toBe(1);
    expect(err.join('')).toContain('out of date');
  });

  it('has a table row for every member of every object, with type, required, limits and description', () => {
    const page = generateManifestPage(layoutFor(repo()));
    expect(page).toContain('| Field | Type | Required | Limits and rules | Description |');
    for (const field of ['id', 'permissions.network', 'bundle.sha256', 'settings[].default', 'settings[].options[].value']) {
      expect(page).toContain(`| \`${field}\` |`);
    }
  });

  it('stops when a member has no description', () => {
    const docs = repo((s) => s.replace(/,\s*"description": "The name the app shows for the plugin\.[^"]*"/, ''));
    expect(() => generateManifestPage(layoutFor(docs))).toThrow(GenError);
  });

  it('stops when the schema uses a keyword it cannot show', () => {
    const docs = repo((s) => s.replace('"type": "object",\n  "required": ["id"', '"type": "object",\n  "dependentRequired": {},\n  "required": ["id"'));
    expect(() => generateManifestPage(layoutFor(docs))).toThrow(/not supported/);
  });
});
