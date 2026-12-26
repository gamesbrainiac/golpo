import { cpSync, mkdirSync, mkdtempSync, rmSync, symlinkSync, readdirSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { checkLinks, externalLinks, runCheckLinksCli, runExternalLinksCli } from '../src/docs/check-links.js';
import { checkLockstep, findTargetMismatches, runCheckLockstepCli } from '../src/docs/check-lockstep.js';
import { layoutFor } from '../src/docs/paths.js';

const here = dirname(fileURLToPath(import.meta.url));
const sdkDir = resolve(here, '..');
const realDocs = resolve(here, '../../../docs/plugins');

let scratch: string;
beforeEach(() => {
  scratch = mkdtempSync(join(tmpdir(), 'golpo-docs-lockstep-'));
});
afterEach(() => {
  rmSync(scratch, { recursive: true, force: true });
});

/** A scratch repository: a copy of docs/plugins and the SDK folder linked in (types are read from it). */
function scratchRepo(): string {
  const docs = join(scratch, 'docs/plugins');
  mkdirSync(dirname(docs), { recursive: true });
  cpSync(realDocs, docs, { recursive: true, filter: (source) => !source.split(/[\\/]/).includes('node_modules') });
  const sdk = join(scratch, 'packages/plugin_sdk');
  mkdirSync(sdk, { recursive: true });
  for (const name of readdirSync(sdkDir)) if (name !== 'docs-dist') symlinkSync(join(sdkDir, name), join(sdk, name));
  return docs;
}

const run = (argv: string[], docs = realDocs, env: Record<string, string> = {}) => {
  let out = '';
  let err = '';
  const code = runCheckLockstepCli(argv, { docs, env }, (t) => (out += t), (t) => (err += t));
  return { code, out, err };
};

describe('the lockstep check', () => {
  it('fails a change to the types with no change under docs/plugins', () => {
    const result = checkLockstep(['packages/plugin_sdk/types/host.d.ts', 'README.md']);
    expect(result.problems).toHaveLength(1);
    expect(result.problems[0]).toContain('docs/plugins/');
    expect(result.problems[0]).toContain('packages/plugin_sdk/types/host.d.ts');
  });

  it('watches the manifest schema and the limits too', () => {
    expect(checkLockstep(['packages/plugin_sdk/schema/manifest.schema.json']).problems).toHaveLength(1);
    expect(checkLockstep(['packages/plugin_sdk/policy/limits.json']).problems).toHaveLength(1);
  });

  it('passes when the docs changed too, including only a generated reference page', () => {
    expect(checkLockstep(['packages/plugin_sdk/types/host.d.ts', 'docs/plugins/guides/security.md']).problems).toEqual([]);
    expect(checkLockstep(['packages/plugin_sdk/policy/limits.json', 'docs/plugins/reference/limits.md']).problems).toEqual([]);
  });

  it('ignores changes to other files', () => {
    expect(checkLockstep(['packages/plugin_sdk/src/cli.ts', 'packages/plugin_sdk/policy/public-suffix.json']).problems).toEqual([]);
  });

  it('is skipped, saying so, with no base (exit 0)', () => {
    const { code, out } = run([]);
    expect(code).toBe(0);
    expect(out).toContain('no base given');
  });

  it('fails the CLI on a types-only change given by --changed, and passes with a docs change', () => {
    const failing = run(['--changed', 'packages/plugin_sdk/types/host.d.ts']);
    expect(failing.code).toBe(1);
    expect(failing.err).toContain('docs/plugins/');
    expect(run(['--changed', 'packages/plugin_sdk/types/host.d.ts', '--changed', 'docs/plugins/README.md']).code).toBe(0);
  });

  it('refuses an unknown argument', () => {
    expect(run(['--nope']).code).toBe(2);
  });
});

describe('the targets check', () => {
  it('names the pages whose targets differ', () => {
    expect(findTargetMismatches(new Map([['guides/a.md', '1.0'], ['guides/b.md', '0.9']]), '1.0')).toEqual([
      'guides/b.md:1: targets "0.9" is not the host API version the SDK types declare ("1.0")',
    ]);
  });

  it('passes the real docs against the version the types declare', () => {
    const result = run([]);
    expect(result.err).toBe('');
    expect(result.out).toMatch(/pages all target host API \d+\.\d+/);
  });

  it('fails the CLI naming a page with another version', () => {
    const docs = scratchRepo();
    const page = join(docs, 'guides/security.md');
    writeFileSync(page, readFileSync(page, 'utf8').replace(/^targets:.*$/m, 'targets: "0.9"'));
    const result = run([], docs);
    expect(result.code).toBe(1);
    expect(result.err).toContain('guides/security.md:1: targets "0.9"');
  });
});

describe('the link and anchor check', () => {
  it('passes the real docs', () => {
    const result = checkLinks(layoutFor(realDocs));
    expect(result.problems).toEqual([]);
    expect(result.links).toBeGreaterThan(0);
  });

  it('names the page and the link of a missing page and a missing anchor', () => {
    const docs = scratchRepo();
    writeFileSync(
      join(docs, 'guides/broken.md'),
      '---\ntitle: Broken\ntargets: "1.0"\n---\n\n# Broken\n\nSee [gone](gone.md), [here](#no-such-anchor), [there](security.md#no-such-section) and [fine](security.md#what-the-sandbox-forbids).\n',
    );
    const { problems } = checkLinks(layoutFor(docs));
    expect(problems).toHaveLength(3);
    expect(problems[0]).toMatch(/^guides\/broken\.md:8: link "gone\.md" points to a missing file/);
    expect(problems[1]).toContain('"#no-such-anchor"');
    expect(problems[2]).toContain('"#no-such-section" in guides/security.md');
  });

  it('uses the build ids: a repeated heading gets -1, and a link into a generated page counts', () => {
    const docs = scratchRepo();
    writeFileSync(
      join(docs, 'guides/twice.md'),
      '---\ntitle: Twice\ntargets: "1.0"\n---\n\n# Twice\n\n## Same\n\n## Same\n\n[second](#same-1) [third](#same-2) [host](../reference/host-api.md#nothing-like-this)\n',
    );
    const { problems } = checkLinks(layoutFor(docs));
    expect(problems.map((p) => p.replace(/^.*link /, ''))).toEqual([
      '"#same-2" points to a missing anchor "#same-2" in guides/twice.md',
      '"../reference/host-api.md#nothing-like-this" points to a missing anchor "#nothing-like-this" in reference/host-api.md',
    ]);
  });

  it('fails the CLI with exit 1 naming the page', () => {
    const docs = scratchRepo();
    writeFileSync(join(docs, 'guides/x.md'), '---\ntitle: X\ntargets: "1.0"\n---\n\n[a](../../../../outside.md)\n');
    let err = '';
    const code = runCheckLinksCli(['--docs', docs], { docs }, () => undefined, (t) => (err += t));
    expect(code).toBe(1);
    expect(err).toContain('guides/x.md:6');
    expect(err).toContain('outside the repository');
  });
});

describe('the external link job', () => {
  it('lists external links without fetching, and with --fetch fails on a bad one', async () => {
    const docs = scratchRepo();
    writeFileSync(join(docs, 'guides/ext.md'), '---\ntitle: Ext\ntargets: "1.0"\n---\n\n[ok](https://example.test/ok) [bad](https://example.test/bad)\n');
    // The real pages, which the scratch repository copies, have external links of their own.
    expect(externalLinks(layoutFor(docs)).map((r) => r.href).filter((href) => href.includes('example.test'))).toEqual(['https://example.test/ok', 'https://example.test/bad']);
    let out = '';
    expect(await runExternalLinksCli(['--docs', docs], { docs }, (t) => (out += t))).toBe(0);
    expect(out).toContain('not fetched');
    let err = '';
    const fetcher = async (url: string): Promise<number> => (url.endsWith('/bad') ? 404 : 200);
    expect(await runExternalLinksCli(['--docs', docs, '--fetch'], { docs }, () => undefined, (t) => (err += t), fetcher)).toBe(1);
    expect(err).toContain('guides/ext.md:6: https://example.test/bad answers 404');
  });
});
