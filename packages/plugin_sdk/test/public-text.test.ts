// The guardrail on public text (scripts/public-text.mjs): the plugin docs and everything the SDK package ships hold no
// ticket ids, plan names, internal decisions or local paths. The built site is covered by docs-site.test.ts and the
// tarball by sdk-pack-check.test.ts, with the same rules.
import { readFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';
import { EXCEPTIONS, checkPublicText, publicDocs, scanText, shippedSources } from '../scripts/public-text.mjs';

const packageRoot = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const repoRoot = resolve(packageRoot, '../..');
const prefixes = JSON.parse(readFileSync(resolve(repoRoot, 'tools/board/prefixes.json'), 'utf8')) as Record<string, string>;

describe('public text', () => {
  it('holds nothing internal in docs/plugins and in what the package ships', () => {
    expect(checkPublicText().problems).toEqual([]);
  });

  it('covers the pages, the examples and every kind of shipped file, but not the maintainer runbook', () => {
    const docs = publicDocs(resolve(repoRoot, 'docs/plugins'));
    expect(docs).toEqual(expect.arrayContaining(['README.md', 'STYLE.md', 'guides/combined.md', 'reference/errors.md', 'examples/account/src/index.ts']));
    expect(docs).not.toContain('publishing-the-sdk.md');
    expect(shippedSources(packageRoot)).toEqual(
      expect.arrayContaining(['README.md', 'WALKTHROUGH.md', 'src/cli.ts', 'types/host.d.ts', 'skills/golpo-plugin/SKILL.md', 'templates/default/README.md', 'engine/provenance.json']),
    );
    const files = (JSON.parse(readFileSync(resolve(packageRoot, 'package.json'), 'utf8')) as { files: string[] }).files;
    const built = ['dist/', 'docs-dist/', 'docs-src/', 'engine/golpo_qjs.wasm'];
    for (const entry of files.filter((f) => !built.includes(f))) {
      expect(shippedSources(packageRoot).some((name) => name === entry || name.startsWith(entry)), entry).toBe(true);
    }
  });

  it.each(Object.entries(prefixes))('fails on a ticket id of %s and on the plan name %s', (prefix, plan) => {
    expect(scanText('page.md', `ok\nsee ${prefix}-123 for this`)).toEqual([expect.stringContaining(`page.md:2: "${prefix}-123" is an internal ticket id`)]);
    expect(scanText('page.md', `the plan ${plan} says`)).toHaveLength(1);
  });

  it.each([
    'deferred to task 4.2',
    'the owner decision of 2026-12-15',
    'as in design D9',
    'comes after the first milestone',
    'Some plugin specs ask for it',
    'accepted (spec: Account plugin)',
    'exits 2 until its task lands',
    'held by the Golpo owner',
    'see /Users/anna/Code/x',
  ])('fails on internal wording: %s', (text) => {
    expect(scanText('page.md', text).length).toBeGreaterThan(0);
  });

  it.each(['aes-256-gcm and SHA-256', 'a public suffix that many owners share', 'an agent that writes a plugin', 'the RFC 8785 specification', 'the path /Users/someone/x'])(
    'accepts ordinary wording: %s',
    (text) => {
      expect(scanText('page.md', text)).toEqual([]);
    },
  );

  it('allows a named exception with a reason, in the source and in its compiled file, and nowhere else', () => {
    const exceptions = [{ file: 'src/a.ts', text: 'REF-1', reason: 'a fixture value' }];
    expect(scanText('src/a.ts', 'REF-1', exceptions)).toEqual([]);
    expect(scanText('dist/a.js', 'REF-1', exceptions)).toEqual([]);
    expect(scanText('dist/a.d.ts', 'REF-1', exceptions)).toEqual([]);
    expect(scanText('src/b.ts', 'REF-1', exceptions)).toHaveLength(1);
    expect(scanText('src/a.ts', 'REF-2', exceptions)).toHaveLength(1);
  });

  it('refuses an exception with no reason and one that matches nothing', () => {
    expect(scanText('src/a.ts', 'REF-1', [{ file: 'src/a.ts', text: 'REF-1', reason: ' ' }])).toHaveLength(1);
    const { problems } = checkPublicText({
      exceptions: [...EXCEPTIONS, { file: 'README.md', text: 'REF-1', reason: '' }, { file: 'README.md', text: 'REF-2', reason: 'old' }],
    });
    expect(problems).toEqual(['exception for "REF-1" in README.md has no reason', 'exception for "REF-2" in README.md matches nothing: remove it']);
  });
});
