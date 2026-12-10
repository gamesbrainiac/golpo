// definePlugin at run time (REF-104): the checks it makes while the bundle loads, what it returns, and the
// comparison of a declaration with the manifest. (Its types are tested by `npm run test:types`; its use in a
// bundle by test/build.test.ts.)
import { readFileSync, readdirSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';
import {
  CAPABILITY_ENTRY_POINTS,
  DECLARATION_KEY,
  checkDeclaration,
  definePlugin,
  type RuntimeDeclaration,
} from '../src/plugin/index.js';

const noop = async (): Promise<void> => undefined;
const search = { search: noop, getDetails: noop };

describe('definePlugin', () => {
  it('returns its second argument itself and keeps the declaration where Object.keys does not see it', () => {
    const declaration: RuntimeDeclaration = { apiVersion: '1.0', capabilities: ['search'] };
    const entries = definePlugin(declaration, search);
    expect(entries).toBe(search);
    expect(Object.keys(entries)).toEqual(['search', 'getDetails']);
    expect((entries as unknown as Record<symbol, unknown>)[DECLARATION_KEY]).toBe(declaration);
    expect(DECLARATION_KEY).toBe(Symbol.for('golpo.plugin.declaration'));
  });

  it('accepts a frozen entries object and extra entry points of capabilities not declared', () => {
    expect(() => definePlugin({ apiVersion: '1.0', capabilities: ['search'] }, Object.freeze({ ...search }))).not.toThrow();
    expect(() => definePlugin({ apiVersion: '1.0', capabilities: ['search'] }, { ...search, getDownload: noop })).not.toThrow();
  });

  it('requires every entry point of every declared capability', () => {
    for (const [capability, names] of Object.entries(CAPABILITY_ENTRY_POINTS)) {
      const declaration: RuntimeDeclaration = {
        apiVersion: '1.0',
        capabilities: [capability],
        ...(capability === 'account' ? { permissions: { signIn: ['login.example.org'] } } : {}),
      };
      const all = Object.fromEntries(names.map((name) => [name, noop]));
      expect(() => definePlugin(declaration, all), capability).not.toThrow();
      for (const name of names) {
        const without = Object.fromEntries(names.filter((n) => n !== name).map((n) => [n, noop]));
        expect(() => definePlugin(declaration, without), `${capability} without ${name}`).toThrow(new RegExp(`missing entry points: ${name} \\(${capability}\\)`));
        expect(() => definePlugin(declaration, { ...without, [name]: 'not a function' }), `${name} not a function`).toThrow(/missing entry points/);
      }
    }
  });

  it('refuses a malformed declaration with a TypeError that says what is wrong', () => {
    const bad = (declaration: unknown, entries: unknown = {}): (() => unknown) =>
      () => definePlugin(declaration as RuntimeDeclaration, entries as object);
    expect(bad(undefined)).toThrow(TypeError);
    expect(bad(null)).toThrow(/first argument must be the declaration/);
    expect(bad({ capabilities: [] })).toThrow(/apiVersion must be a string like "1.0"/);
    expect(bad({ apiVersion: '1', capabilities: [] })).toThrow(/apiVersion/);
    expect(bad({ apiVersion: '1.0' })).toThrow(/capabilities must be a list/);
    expect(bad({ apiVersion: '1.0', capabilities: [1] })).toThrow(/capabilities must be a list/);
    expect(bad({ apiVersion: '1.0', capabilities: ['nope'] })).toThrow(/unknown capability "nope"/);
    expect(bad({ apiVersion: '1.0', capabilities: ['toString'] })).toThrow(/unknown capability "toString"/);
    expect(bad({ apiVersion: '1.0', capabilities: ['texts', 'texts'] })).toThrow(/declared twice/);
    expect(bad({ apiVersion: '1.0', capabilities: [], permissions: 'x' })).toThrow(/permissions must be an object/);
    expect(bad({ apiVersion: '1.0', capabilities: ['account'] })).toThrow(/needs permissions.signIn/);
    expect(bad({ apiVersion: '1.0', capabilities: ['account'], permissions: { signIn: [] } })).toThrow(/needs permissions.signIn/);
    expect(bad({ apiVersion: '1.0', capabilities: [], permissions: { signIn: ['a.example.org'] } })).toThrow(/needs the account capability/);
    expect(bad({ apiVersion: '1.0', capabilities: [] }, null)).toThrow(/second argument must be an object/);
  });

  it('is a module of the sandbox: it imports nothing', () => {
    const source = readFileSync(join(dirname(fileURLToPath(import.meta.url)), '..', 'src', 'plugin', 'define-plugin.ts'), 'utf8');
    expect(source).not.toMatch(/^\s*import\s/m);
    expect(source).not.toMatch(/\b(process|Buffer|require)\b\./);
    expect(readdirSync(join(dirname(fileURLToPath(import.meta.url)), '..', 'src', 'plugin')).sort()).toEqual([
      'check-declaration.ts',
      'define-plugin.ts',
      'index.ts',
    ]);
  });
});

describe('checkDeclaration', () => {
  const manifest = {
    apiVersion: '1.0',
    capabilities: ['search', 'account'],
    permissions: { network: ['api.example.org', 'login.example.org'], secureStorage: true, signIn: ['login.example.org'] },
  };
  const declaration: RuntimeDeclaration = {
    apiVersion: '1.0',
    capabilities: ['account', 'search'],
    permissions: { network: ['login.example.org', 'api.example.org'], secureStorage: true, signIn: ['login.example.org'] },
  };

  it('finds nothing when they agree, whatever the order', () => {
    expect(checkDeclaration(declaration, manifest)).toEqual([]);
    expect(checkDeclaration({ apiVersion: '1.0', capabilities: ['search'] }, { apiVersion: '1.0', capabilities: ['search'], permissions: { network: [], secureStorage: false } })).toEqual([]);
  });

  it('names every field that differs', () => {
    const problems = checkDeclaration(
      { apiVersion: '1.1', capabilities: ['search'], permissions: { network: ['other.example.org'], secureStorage: false } },
      manifest,
    );
    expect(problems.map((p) => p.field)).toEqual(['apiVersion', 'capabilities', 'permissions.network', 'permissions.secureStorage', 'permissions.signIn']);
    expect(problems[0]?.message).toBe('definePlugin declares "1.1" but the manifest says "1.0"');
    expect(problems[1]?.message).toBe('definePlugin declares [search] but the manifest says [account, search]');
  });

  it('copes with a manifest that is not an object', () => {
    expect(checkDeclaration({ apiVersion: '1.0', capabilities: [] }, null).map((p) => p.field)).toEqual(['apiVersion']);
  });
});
