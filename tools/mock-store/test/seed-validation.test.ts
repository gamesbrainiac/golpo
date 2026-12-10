import { cpSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { afterEach, describe, expect, it } from 'vitest';
import { createApp } from '../src/app.ts';
import { packageDir } from '../src/config.ts';
import { SeedError, loadSeed } from '../src/state/seed.ts';

const dirs: string[] = [];

afterEach(() => {
  for (const d of dirs.splice(0)) rmSync(d, { recursive: true, force: true });
});

function seedWith(file: string, content: unknown): string {
  const dir = mkdtempSync(join(tmpdir(), 'mock-store-seed-'));
  dirs.push(dir);
  cpSync(join(packageDir, 'seed'), dir, { recursive: true });
  writeFileSync(join(dir, file), typeof content === 'string' ? content : JSON.stringify(content));
  return dir;
}

const user = { id: 'u1', username: 'a', displayName: 'A', password: 'p', credits: 1 };

describe('seed validation', () => {
  const cases: [string, string, unknown, RegExp][] = [
    ['invalid JSON', 'users.json', '{ nope', /users\.json is not valid JSON/],
    ['missing users array', 'users.json', {}, /users\.json: users must be an array/],
    ['negative credits', 'users.json', { users: [{ ...user, credits: -1 }] }, /users\[0\]\.credits must be a non-negative integer/],
    ['fractional credits', 'users.json', { users: [{ ...user, credits: 1.5 }] }, /credits must be a non-negative integer/],
    ['missing username', 'users.json', { users: [{ ...user, username: '' }] }, /users\[0\]\.username must be a non-empty string/],
    ['duplicate username', 'users.json', { users: [user, { ...user, id: 'u2' }] }, /duplicate value "a"/],
    ['empty marketplaces', 'catalogue.json', { marketplaces: [], titles: [] }, /marketplaces must not be empty/],
    ['title not an object', 'catalogue.json', { marketplaces: ['us'], titles: [3] }, /titles\[0\] must be an object/],
    ['client without redirect addresses', 'clients.json', { clients: [{ clientId: 'c', redirectUris: [] }] }, /redirectUris must not be empty/],
  ];
  it.each(cases)('rejects %s with a clear message', (_name, file, content, message) => {
    const dir = seedWith(file, content);
    expect(() => loadSeed(dir)).toThrow(SeedError);
    expect(() => loadSeed(dir)).toThrow(message);
    expect(() => createApp({ seedDir: dir })).toThrow(message);
  });

  it('names a missing file', () => {
    const dir = seedWith('users.json', { users: [user] });
    rmSync(join(dir, 'clients.json'));
    expect(() => loadSeed(dir)).toThrow(/clients\.json cannot be read/);
  });
});
