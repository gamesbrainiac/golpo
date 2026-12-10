import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';
import { EXIT_USAGE, type Output, run } from '../src/cli.js';

const here = dirname(fileURLToPath(import.meta.url));
const packageVersion = (JSON.parse(readFileSync(join(here, '..', 'package.json'), 'utf8')) as { version: string })
  .version;

function capture(): Output & { stdout: string; stderr: string } {
  const io = {
    stdout: '',
    stderr: '',
    out(text: string) {
      io.stdout += text;
    },
    err(text: string) {
      io.stderr += text;
    },
  };
  return io;
}

describe('golpo-plugin CLI placeholder', () => {
  it('prints the package version for --version and exits 0', () => {
    const io = capture();
    expect(run(['--version'], io)).toBe(0);
    expect(io.stdout.trim()).toBe(packageVersion);
    expect(io.stderr).toBe('');
  });

  it('prints usage listing the commands for --help and exits 0', () => {
    const io = capture();
    expect(run(['--help'], io)).toBe(0);
    expect(io.stdout).toContain('Usage: golpo-plugin');
    for (const name of ['init', 'validate', 'build', 'keygen', 'sign', 'pack', 'verify', 'test']) {
      expect(io.stdout).toContain(name);
    }
  });

  it('treats init without a directory as a usage error and exits 2', () => {
    const io = capture();
    expect(run(['init'], io)).toBe(EXIT_USAGE);
    expect(io.stderr).toContain('init takes exactly one directory, got 0');
    expect(io.stdout).toBe('');
  });

  it('rejects an unknown command with exit 2', () => {
    const io = capture();
    expect(run(['frobnicate'], io)).toBe(EXIT_USAGE);
    expect(io.stderr).toContain('unknown command: frobnicate');
  });
});
