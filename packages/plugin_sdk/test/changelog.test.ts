// The package ships CHANGELOG.md, and its newest section is the version of package.json (release check, task 7.39).
import { readFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';
import { ALLOWLIST, checkListing } from '../scripts/check-package.mjs';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const pkg = JSON.parse(readFileSync(resolve(root, 'package.json'), 'utf8')) as { version: string; files: string[] };

describe('CHANGELOG.md', () => {
  it('names the package version in its newest section and the host API it targets', () => {
    const text = readFileSync(resolve(root, 'CHANGELOG.md'), 'utf8');
    const first = /^## (\d+\.\d+\.\d+) \(host API (\d+\.\d+)\)$/m.exec(text);
    expect(first?.[1]).toBe(pkg.version);
    expect(first?.[2]).toBe('1.3');
  });

  it('is in the files of the package and on the allowlist, and a package without it is refused', () => {
    expect(pkg.files).toContain('CHANGELOG.md');
    expect(ALLOWLIST.some((r: RegExp) => r.test('CHANGELOG.md'))).toBe(true);
    const problems = checkListing({ files: [{ path: 'package.json', size: 1 }], size: 1, unpackedSize: 1 });
    expect(problems.join('\n')).toContain('CHANGELOG');
  });

  it('is the version that the getting-started page shows for `golpo-plugin --version`', () => {
    const page = readFileSync(resolve(root, '../../docs/plugins/guides/getting-started.md'), 'utf8');
    const shown = /npx golpo-plugin --version\n```\n\n```text output\n(\S+)\n```/.exec(page);
    expect(shown?.[1]).toBe(pkg.version);
  });
});
