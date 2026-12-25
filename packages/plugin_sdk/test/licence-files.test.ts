// The SDK's licence files (task 7.34): the packed file list carries LICENSE and THIRD_PARTY_NOTICES.md, the
// licence field is MIT, and the notices name every runtime package that the lockfile resolves. Offline: npm
// pack --dry-run runs with --ignore-scripts, so the docs build (prepack) does not run here.
import { spawnSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';

const sdkDir = join(dirname(fileURLToPath(import.meta.url)), '..');
const readText = (rel: string): string => readFileSync(join(sdkDir, rel), 'utf8');

interface PackedFile {
  readonly path: string;
}

function packedPaths(): string[] {
  const env = {
    ...process.env,
    npm_config_offline: 'true',
    npm_config_audit: 'false',
    npm_config_fund: 'false',
    npm_config_update_notifier: 'false',
  };
  const packed = spawnSync('npm', ['pack', '--dry-run', '--json', '--ignore-scripts'], {
    cwd: sdkDir,
    env,
    encoding: 'utf8',
    maxBuffer: 64 * 1024 * 1024,
  });
  expect(packed.status, packed.stderr).toBe(0);
  const listing = JSON.parse(packed.stdout) as { files: PackedFile[] }[];
  return listing[0]?.files.map((f) => f.path) ?? [];
}

describe('SDK licence files', () => {
  it('packs LICENSE and THIRD_PARTY_NOTICES.md at the package root', () => {
    const paths = packedPaths();
    expect(paths).toContain('LICENSE');
    expect(paths).toContain('THIRD_PARTY_NOTICES.md');
  });

  it('declares the MIT licence and carries the MIT text with the author line', () => {
    const pkg = JSON.parse(readText('package.json')) as { license?: string };
    expect(pkg.license).toBe('MIT');
    const licence = readText('LICENSE');
    expect(licence.startsWith('MIT License\n')).toBe(true);
    expect(licence).toContain('Copyright (c) 2026 Nafiul Islam');
  });

  it('names every runtime package the lockfile resolves in the notices', () => {
    const lock = JSON.parse(readText('package-lock.json')) as {
      packages: Record<string, { dev?: boolean; optional?: boolean; version?: string }>;
    };
    const notices = readText('THIRD_PARTY_NOTICES.md');
    const runtime = Object.entries(lock.packages)
      .filter(([key, meta]) => key !== '' && !meta.dev && !meta.optional)
      .map(([key]) => key.slice(key.lastIndexOf('node_modules/') + 'node_modules/'.length));
    expect(runtime.length).toBeGreaterThan(0);
    for (const name of runtime) {
      expect(notices, `THIRD_PARTY_NOTICES.md must name ${name}`).toContain(`| ${name} |`);
    }
  });
});

describe('SDK publishing fields (task 7.36)', () => {
  const pkg = JSON.parse(readText('package.json')) as Record<string, unknown>;

  it('is publishable: not private, public access, repository, homepage and engines', () => {
    expect(pkg.private).toBeUndefined();
    expect(pkg.name).toBe('@golpoaudio/plugin-sdk');
    expect(pkg.publishConfig).toEqual({ access: 'public' });
    expect(pkg.repository).toMatchObject({ type: 'git', directory: 'packages/plugin_sdk' });
    expect(pkg.homepage).toBe('https://nafiulis.me/golpo/');
    expect((pkg.engines as { node?: string }).node).toMatch(/^>=22/);
  });

  it('names no author email or other personal contact in package.json', () => {
    expect(pkg.author).toBeUndefined();
    expect(JSON.stringify(pkg)).not.toMatch(/@[a-z0-9-]+\.[a-z]{2,}/i);
  });
});
