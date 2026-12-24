import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { afterEach, describe, expect, it } from 'vitest';
import { validateCommand } from '../src/commands/validate.js';

const dirs: string[] = [];
afterEach(() => {
  for (const d of dirs.splice(0)) rmSync(d, { recursive: true, force: true });
});

function manifest(apiVersion: string): string {
  const dir = mkdtempSync(join(tmpdir(), 'golpo-api-minor-'));
  dirs.push(dir);
  writeFileSync(
    join(dir, 'manifest.json'),
    JSON.stringify({
      id: 'org.example.books',
      name: 'Example Books',
      version: '1.0.0',
      apiVersion,
      description: 'Test plugin.',
      author: { name: 'Example' },
      capabilities: ['search'],
      permissions: { network: ['example.org'], secureStorage: false },
      bundle: { file: 'plugin.js', sha256: '' },
    }),
  );
  return dir;
}

function validate(dir: string): { code: number; out: string } {
  let out = '';
  const code = validateCommand([dir], { io: { out: (t) => (out += t), err: (t) => (out += t) }, cwd: dir, env: {} });
  return { code, out };
}

describe('validate: newer API minor', () => {
  it('warns that types for a newer minor are unavailable and still exits 0', () => {
    const { code, out } = validate(manifest('1.9'));
    expect(code).toBe(0);
    expect(out).toMatch(/^warning: .*types for API version 1\.9 are unavailable/m);
  });

  it('is silent for the targeted minor', () => {
    const { code, out } = validate(manifest('1.0'));
    expect(code).toBe(0);
    expect(out).not.toMatch(/warning/);
  });
});
