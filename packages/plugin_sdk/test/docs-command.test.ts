import { existsSync, mkdirSync, rmSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, describe, expect, it } from 'vitest';
import { EXIT_OK, EXIT_USAGE, type Output, run } from '../src/cli.js';
import { DOCS_ENTRY } from '../src/commands/docs.js';

const packageRoot = join(dirname(fileURLToPath(import.meta.url)), '..');
const entry = join(packageRoot, DOCS_ENTRY);
const sources = join(packageRoot, 'docs-src', 'README.md');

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

/** Creates `file` (and its folder) when the build has not produced it, and removes only what it created. */
const created: string[] = [];
function ensure(file: string): void {
  if (existsSync(file)) return;
  mkdirSync(dirname(file), { recursive: true });
  writeFileSync(file, 'stand-in for the built docs');
  created.push(file);
}
afterEach(() => {
  for (const file of created.splice(0)) rmSync(file, { force: true });
});

describe('golpo-plugin docs', () => {
  it('prints the absolute path of the packaged entry page and exits 0', () => {
    ensure(entry);
    const io = capture();
    expect(run(['docs'], io)).toBe(EXIT_OK);
    expect(io.stdout).toBe(`${entry}\n`);
    expect(io.stderr).toBe('');
  });

  it('prints the folder of the Markdown sources with --sources', () => {
    ensure(sources);
    const io = capture();
    expect(run(['docs', '--sources'], io)).toBe(EXIT_OK);
    expect(io.stdout).toBe(`${join(packageRoot, 'docs-src')}\n`);
  });

  it('lists docs in the usage and prints its own usage for --help', () => {
    const top = capture();
    run(['--help'], top);
    expect(top.stdout).toContain('docs');
    expect(top.stdout).not.toMatch(/docs[^\n]*not implemented/);
    const io = capture();
    expect(run(['docs', '--help'], io)).toBe(EXIT_OK);
    expect(io.stdout).toContain('Usage: golpo-plugin docs');
  });

  it('refuses extra arguments and unknown options with exit 2', () => {
    const extra = capture();
    expect(run(['docs', 'page'], extra)).toBe(EXIT_USAGE);
    expect(extra.stderr).toContain('docs takes no arguments');
    const unknown = capture();
    expect(run(['docs', '--open'], unknown)).toBe(EXIT_USAGE);
    expect(unknown.stderr).toContain('unknown option --open');
  });

  it('does not touch the network', () => {
    ensure(entry);
    const original = globalThis.fetch;
    globalThis.fetch = (() => {
      throw new Error('network used');
    }) as typeof fetch;
    try {
      expect(run(['docs'], capture())).toBe(EXIT_OK);
    } finally {
      globalThis.fetch = original;
    }
  });
});
