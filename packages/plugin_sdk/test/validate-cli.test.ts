import { spawnSync } from 'node:child_process';
import { cpSync, mkdirSync, mkdtempSync, rmSync, symlinkSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { type Output, run } from '../src/cli.js';
import { getLimits } from '../src/policy/limits.js';

const sdkDir = join(dirname(fileURLToPath(import.meta.url)), '..');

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

const goodManifest = {
  id: 'org.example.catalog',
  name: 'Example catalogue',
  version: '1.2.0',
  author: { name: 'Example Author' },
  description: 'Searches an example catalogue.',
  apiVersion: '1.0',
  capabilities: ['search'],
  permissions: { network: ['example.org', '*.example.org'], secureStorage: false },
  bundle: { file: 'bundle.js', sha256: 'a'.repeat(64) },
};

/** The good manifest with `version` removed. */
function withoutVersion(): Record<string, unknown> {
  return Object.fromEntries(Object.entries(goodManifest).filter(([key]) => key !== 'version'));
}

let root: string;
let counter = 0;

/** A fresh plugin directory; `manifest` is written as given (a string or bytes verbatim, an object as JSON). */
function pluginDir(manifest?: unknown): string {
  const dir = join(root, `plugin-${counter++}`);
  mkdirSync(dir);
  if (manifest !== undefined) {
    const content =
      typeof manifest === 'string' || manifest instanceof Uint8Array ? manifest : JSON.stringify(manifest, null, 2);
    writeFileSync(join(dir, 'manifest.json'), content);
  }
  return dir;
}

beforeAll(() => {
  root = mkdtempSync(join(tmpdir(), 'golpo-validate-'));
});
afterAll(() => {
  rmSync(root, { recursive: true, force: true });
});

describe('golpo-plugin validate', () => {
  it('accepts a valid manifest, prints one line and exits 0', () => {
    const io = capture();
    const dir = pluginDir(goodManifest);
    expect(run(['validate', dir], io)).toBe(0);
    expect(io.stdout).toBe(`${join(dir, 'manifest.json')}: valid (org.example.catalog 1.2.0)\n`);
    expect(io.stderr).toBe('');
  });

  it('defaults to the current directory', () => {
    const dir = pluginDir(goodManifest);
    const before = process.cwd();
    process.chdir(dir);
    try {
      const io = capture();
      expect(run(['validate'], io)).toBe(0);
      expect(io.stdout).toContain('valid');
    } finally {
      process.chdir(before);
    }
  });

  it('accepts a path to the manifest file itself', () => {
    const dir = pluginDir(goodManifest);
    const io = capture();
    expect(run(['validate', join(dir, 'manifest.json')], io)).toBe(0);
  });

  it('lists a missing version and an invalid id together, in one run', () => {
    const rest = withoutVersion();
    const dir = pluginDir({ ...rest, id: 'Not An Id' });
    const io = capture();
    expect(run(['validate', dir], io)).toBe(1);
    expect(io.stdout).toContain('2 problems');
    expect(io.stdout).toMatch(/manifest\.invalid-field {2}id: /);
    expect(io.stdout).toMatch(/manifest\.missing-field {2}version: /);
    expect(io.stderr).toBe('');
  });

  it('lists an invalid id and the permission *.com together when nothing is missing', () => {
    const dir = pluginDir({ ...goodManifest, id: 'Not An Id', permissions: { network: ['*.com'], secureStorage: false } });
    const io = capture();
    expect(run(['validate', dir], io)).toBe(1);
    expect(io.stdout).toContain('2 problems');
    expect(io.stdout).toMatch(/manifest\.invalid-field {2}id: /);
    expect(io.stdout).toMatch(/manifest\.invalid-permission {2}permissions\.network\[0\]: /);
  });

  it('does not run the permission rules while a field is missing, as in the app', () => {
    // The app's structural errors stop its semantic rules (vectors README), so `*.com` is not reported here.
    const rest = withoutVersion();
    const dir = pluginDir({ ...rest, permissions: { network: ['*.com'], secureStorage: false } });
    const io = capture();
    expect(run(['validate', dir], io)).toBe(1);
    expect(io.stdout).toContain('1 problem');
    expect(io.stdout).not.toContain('manifest.invalid-permission');
  });

  it('reports a duplicate key with the manifest.duplicate-key code', () => {
    const dir = pluginDir('{"id":"org.example.a","id":"org.example.b"}');
    const io = capture();
    expect(run(['validate', dir], io)).toBe(1);
    expect(io.stdout).toContain('manifest.duplicate-key  id:');
  });

  it('reports malformed JSON as manifest.malformed', () => {
    const io = capture();
    expect(run(['validate', pluginDir('{"id": ')], io)).toBe(1);
    expect(io.stdout).toContain('manifest.malformed');
    expect(io.stdout).not.toContain('    at ');
  });

  it('reports non-UTF-8 bytes as manifest.invalid-encoding', () => {
    const io = capture();
    expect(run(['validate', pluginDir(Uint8Array.from([0x7b, 0xff, 0x7d]))], io)).toBe(1);
    expect(io.stdout).toContain('manifest.invalid-encoding');
  });

  it('reports a byte order mark as manifest.invalid-encoding', () => {
    const io = capture();
    const bom = Buffer.concat([Buffer.from([0xef, 0xbb, 0xbf]), Buffer.from(JSON.stringify(goodManifest))]);
    expect(run(['validate', pluginDir(bom)], io)).toBe(1);
    expect(io.stdout).toContain('manifest.invalid-encoding');
  });

  it('reports an oversized manifest as package.too-large', () => {
    const max = getLimits().manifest.maxManifestBytes;
    const io = capture();
    expect(run(['validate', pluginDir(' '.repeat(max + 1))], io)).toBe(1);
    expect(io.stdout).toContain('package.too-large');
  });

  it('accepts a manifest of exactly the size limit', () => {
    const max = getLimits().manifest.maxManifestBytes;
    const text = JSON.stringify(goodManifest);
    const io = capture();
    expect(run(['validate', pluginDir(text + ' '.repeat(max - text.length))], io)).toBe(0);
  });

  it('reports a directory without a manifest as package.unreadable', () => {
    const io = capture();
    expect(run(['validate', pluginDir()], io)).toBe(1);
    expect(io.stdout).toContain('package.unreadable');
    expect(io.stdout).toContain('no manifest.json');
  });

  it('reports a path that does not exist as package.unreadable', () => {
    const io = capture();
    expect(run(['validate', join(root, 'missing')], io)).toBe(1);
    expect(io.stdout).toContain('package.unreadable');
  });

  it('reports an unreadable manifest as package.unreadable without a stack trace', () => {
    const dir = pluginDir();
    mkdirSync(join(dir, 'manifest.json'));
    const io = capture();
    // A directory named manifest.json: validate follows it as a directory, finds no manifest inside.
    expect(run(['validate', dir], io)).toBe(1);
    expect(io.stdout).toContain('package.unreadable');
    expect(io.stdout).not.toContain('    at ');
    expect(io.stderr).toBe('');
  });

  it('exits 2 for an unknown option or too many paths', () => {
    const a = capture();
    expect(run(['validate', '--frobnicate'], a)).toBe(2);
    expect(a.stderr).toContain('unknown option');
    const b = capture();
    expect(run(['validate', 'one', 'two'], b)).toBe(2);
    expect(b.stderr).toContain('at most one path');
  });

  it('prints its usage for --help and exits 0', () => {
    const io = capture();
    expect(run(['validate', '--help'], io)).toBe(0);
    expect(io.stdout).toContain('Usage: golpo-plugin validate');
  });
});

describe('golpo-plugin validate as a process', () => {
  let bin: string;

  beforeAll(() => {
    // Build the SDK into a scratch copy shaped like the package (bin/, dist/, policy/, package.json).
    const out = join(root, 'built');
    mkdirSync(out);
    const tsc = spawnSync(
      process.execPath,
      [join(sdkDir, 'node_modules', 'typescript', 'bin', 'tsc'), '-p', 'tsconfig.build.json', '--outDir', join(out, 'dist')],
      { cwd: sdkDir, encoding: 'utf8' },
    );
    expect(tsc.stdout + tsc.stderr).toBe('');
    cpSync(join(sdkDir, 'bin'), join(out, 'bin'), { recursive: true });
    cpSync(join(sdkDir, 'package.json'), join(out, 'package.json'));
    symlinkSync(join(sdkDir, 'policy'), join(out, 'policy'));
    bin = join(out, 'bin', 'golpo-plugin.js');
  }, 60_000);

  const exec = (...args: string[]) => spawnSync(process.execPath, [bin, ...args], { encoding: 'utf8' });

  it('exits 0 and prints the verdict for a valid plugin', () => {
    const r = exec('validate', pluginDir(goodManifest));
    expect(r.status).toBe(0);
    expect(r.stdout).toContain('valid (org.example.catalog 1.2.0)');
  });

  it('exits 1 with every code for an invalid plugin', () => {
    const r = exec('validate', pluginDir({ ...goodManifest, id: 'x', capabilities: ['search', 'search'] }));
    expect(r.status).toBe(1);
    expect(r.stdout).toContain('manifest.invalid-field  id:');
    expect(r.stdout).toContain('manifest.invalid-field  capabilities[1]:');
    expect(r.stderr).toBe('');
  });

  it('exits 1 for a directory without a manifest, with no stack trace', () => {
    const r = exec('validate', pluginDir());
    expect(r.status).toBe(1);
    expect(r.stdout).toContain('package.unreadable');
    expect(r.stderr).toBe('');
  });
});
