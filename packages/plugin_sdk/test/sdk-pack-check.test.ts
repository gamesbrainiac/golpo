// The allowlist of the SDK package check (scripts/sdk-pack-check.mjs and scripts/check-package.mjs):
// a tarball with planted bad files is refused, and every offender is named. The tarballs here are built by hand
// from a temporary folder, so the test needs no network and no build.
import { spawnSync } from 'node:child_process';
import { existsSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { listPages } from '../src/docs/site.js';
import { inspectTarball } from '../scripts/sdk-pack-check.mjs';

interface Inspected {
  readonly problems: string[];
  readonly files: { path: string }[];
}
const inspect = inspectTarball as (tarball: string, into: string) => Inspected;

let dir: string;
beforeEach(() => {
  dir = mkdtempSync(join(tmpdir(), 'golpo-sdk-allowlist-'));
});
afterEach(() => {
  rmSync(dir, { recursive: true, force: true });
});

/** The files a good package holds (the ones check-package.mjs requires, with token contents). */
const GOOD: Record<string, string> = {
  'package.json': '{}',
  'LICENSE': 'MIT License\n',
  'README.md': '# sdk\n',
  'CHANGELOG.md': '# Changelog\n',
  'bin/golpo-plugin.js': '#!/usr/bin/env node\n',
  'dist/cli.js': 'export const x = 1;\n',
  'dist/sign/keys.js': "const PEM_BEGIN = '-----BEGIN PRIVATE KEY-----';\n", // a literal in code is not a key
  'docs-dist/index.html': '<html></html>',
  'docs-src/README.md': '# docs\n',
  'docs-src/guides/getting-started.md': '# start\n',
  'skills/golpo-plugin/SKILL.md': '# skill\n',
  'engine/golpo_qjs.wasm': 'wasm',
  'templates/default/fixtures/sample.json': '{}', // the template ships its own fixtures on purpose
};

function tarballOf(extra: Record<string, string>): string {
  const root = join(dir, 'src', 'package');
  for (const [path, text] of Object.entries({ ...GOOD, ...extra })) {
    mkdirSync(dirname(join(root, path)), { recursive: true });
    writeFileSync(join(root, path), text);
  }
  const tarball = join(dir, 'sdk.tgz');
  const made = spawnSync('tar', ['-czf', tarball, '-C', join(dir, 'src'), 'package'], { encoding: 'utf8' });
  expect(made.status, made.stderr).toBe(0);
  return tarball;
}

describe('SDK package allowlist', () => {
  it('accepts a package that holds only allowed files', () => {
    const { problems } = inspect(tarballOf({}), join(dir, 'out'));
    expect(problems).toEqual([]);
  });

  it('names a planted private key, .env file, test file, source map and internal document', () => {
    const key = `-----BEGIN PRIVATE KEY-----\n${'MC4CAQAwBQYDK2VwBCIEIA'.repeat(4)}\n-----END PRIVATE KEY-----\n`;
    const { problems } = inspect(
      tarballOf({
        'templates/default/signing-key.txt': key,
        'dist/keys/test-key.pem': key,
        '.env': 'TOKEN=abc\n',
        'test/pack.test.ts': 'it("x", () => {});\n',
        'dist/cli.js.map': '{"sources":["/Users/someone/src/cli.ts"]}',
        'docs/internal/notes.md': 'internal\n',
      }),
      join(dir, 'out'),
    );
    const text = problems.join('\n');
    expect(text).toContain('.env is in the package');
    expect(text).toContain('test/pack.test.ts is in the package');
    expect(text).toContain('dist/cli.js.map is in the package but not on the allowlist');
    expect(text).toContain('docs/internal/notes.md is in the package but not on the allowlist');
    expect(text).toContain('dist/keys/test-key.pem is in the package but looks like a key or certificate file');
    expect(text).toContain('templates/default/signing-key.txt holds a private key block');
    expect(text).toContain('dist/keys/test-key.pem holds a private key block');
  });

  it('names a file that holds internal text, in compiled code, a page or a template', () => {
    const { problems } = inspect(
      tarballOf({
        'dist/harness/clock.js': '// The clock (task REF-113).\n',
        'docs-src/guides/search.md': 'This waits for the owner decision.\n',
        'templates/default/README.md': 'See openspec for the plan.\n',
      }),
      join(dir, 'out'),
    );
    expect(problems).toHaveLength(3);
    expect(problems.join('\n')).toContain('dist/harness/clock.js:1: "REF-113" is an internal ticket id');
    expect(problems.join('\n')).toContain('docs-src/guides/search.md:1: "owner decision" is an internal decision');
    expect(problems.join('\n')).toContain('templates/default/README.md:1: "openspec" is the name of an internal tool');
  });

  it('does not take the key header written as a string literal in code for a key', () => {
    const { problems } = inspect(tarballOf({}), join(dir, 'out'));
    expect(problems.filter((p) => p.includes('private key block'))).toEqual([]);
  });
});

describe('the maintainer runbook', () => {
  it('is in docs/plugins but not a page of the documentation site or the package', () => {
    const docs = join(dirname(fileURLToPath(import.meta.url)), '..', '..', '..', 'docs', 'plugins');
    expect(existsSync(join(docs, 'publishing-the-sdk.md'))).toBe(true);
    expect(listPages(docs)).not.toContain('publishing-the-sdk.md');
    expect(listPages(docs)).toContain('guides/publishing.md');
  });
});
