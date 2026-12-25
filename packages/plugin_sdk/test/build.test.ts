// `golpo-plugin build` (REF-107): deterministic bundle, sandbox rules, size limit, manifest update.
import { createHash } from 'node:crypto';
import {
  chmodSync,
  cpSync,
  existsSync,
  mkdirSync,
  mkdtempSync,
  readdirSync,
  readFileSync,
  rmSync,
  symlinkSync,
  writeFileSync,
} from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { runInNewContext } from 'node:vm';
import { version as esbuildVersion } from 'esbuild';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { buildPlugin } from '../src/bundler/build.js';
import { scanSource } from '../src/bundler/scan.js';
import { bannedSpecifierReason } from '../src/bundler/specifiers.js';
import { type Output, run, runAsync } from '../src/cli.js';
import { getLimits } from '../src/policy/limits.js';

const sdkDir = join(dirname(fileURLToPath(import.meta.url)), '..');
const sha256Hex = (bytes: Uint8Array | string): string => createHash('sha256').update(bytes).digest('hex');

let root: string;
beforeEach(() => {
  root = mkdtempSync(join(tmpdir(), 'golpo-build-test-'));
});
afterEach(() => {
  rmSync(root, { recursive: true, force: true });
});

const baseManifest = {
  id: 'org.example.books',
  name: 'Example Books',
  version: '1.0.0',
  author: { name: 'Example Author' },
  description: 'A sample plugin.',
  apiVersion: '1.0',
  capabilities: ['search'],
  permissions: { network: ['example.org'], secureStorage: false },
  bundle: { file: 'plugin.js', sha256: '' },
};

const GOOD_SOURCE = `export default { async search(query) { return { items: [], q: query }; }, async getDetails(id) { return { id }; } };\n`;

/** Creates `files` (relative path to text) under a fresh project directory, in the order given. */
function project(files: Record<string, string> = { 'src/index.ts': GOOD_SOURCE }, manifest: unknown = baseManifest, name = 'proj'): string {
  const dir = join(root, name);
  mkdirSync(dir, { recursive: true });
  if (manifest !== undefined) {
    writeFileSync(join(dir, 'manifest.json'), typeof manifest === 'string' ? manifest : `${JSON.stringify(manifest, null, 2)}\n`);
  }
  for (const [path, text] of Object.entries(files)) {
    mkdirSync(dirname(join(dir, path)), { recursive: true });
    writeFileSync(join(dir, path), text);
  }
  return dir;
}

const read = (dir: string, file: string): Buffer => readFileSync(join(dir, file));
const manifestOf = (dir: string): Record<string, unknown> => JSON.parse(read(dir, 'manifest.json').toString('utf8')) as Record<string, unknown>;

async function build(dir: string, extra: { entry?: string; outFile?: string } = {}) {
  return buildPlugin({ target: dir, ...extra }, root);
}

async function mustBuild(dir: string, extra: { entry?: string; outFile?: string } = {}) {
  const result = await build(dir, extra);
  if (!result.ok) throw new Error(`build failed: ${JSON.stringify(result.problems)}`);
  return result;
}

async function problemsOf(dir: string, extra: { entry?: string; outFile?: string } = {}) {
  const result = await build(dir, extra);
  if (result.ok) throw new Error('expected the build to fail');
  return result.problems;
}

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

/** Evaluates a bundle as the app does: one strict classic script in a fresh global object. */
function load(bundle: Buffer | string): Record<string, unknown> {
  const sandbox: Record<string, unknown> = {};
  runInNewContext(typeof bundle === 'string' ? bundle : bundle.toString('utf8'), sandbox);
  return sandbox;
}

describe('reproducibility', () => {
  const files: Record<string, string> = {
    'src/index.ts': `import { b } from './b.js';\nimport { a } from './a.js';\nexport default { async search() { return a + b; } };\n`,
    'src/a.ts': `export const a: string = 'A';\n`,
    'src/b.ts': `export const b: string = 'B';\n`,
  };

  it('gives byte-identical bundles and hashes in two differently named directories', async () => {
    const one = project(files, baseManifest, 'first');
    const nested = mkdtempSync(join(root, 'another-longer-name-'));
    const two = project(files, baseManifest, join(nested, 'a', 'b', 'second-project'));
    const a = await mustBuild(one);
    const b = await mustBuild(two);
    expect(read(one, 'plugin.js').equals(read(two, 'plugin.js'))).toBe(true);
    expect(a.sha256).toBe(b.sha256);
    expect(manifestOf(one)['bundle']).toEqual(manifestOf(two)['bundle']);
  });

  it('is byte-identical across repeated runs, working directories and file creation order', async () => {
    const dir = project(files);
    await mustBuild(dir);
    const first = read(dir, 'plugin.js');
    for (const cwd of [root, dir, tmpdir()]) {
      await buildPlugin({ target: dir }, cwd);
      expect(read(dir, 'plugin.js').equals(first)).toBe(true);
    }
    const reversed = Object.fromEntries(Object.entries(files).reverse());
    const other = project(reversed, baseManifest, 'reversed');
    await mustBuild(other);
    expect(read(other, 'plugin.js').equals(first)).toBe(true);
  });

  it('contains no absolute path, no home directory and no machine-dependent text', async () => {
    const dir = project({ ...files, 'src/index.ts': `${files['src/index.ts'] as string}export const env = process.env.NODE_ENV;\n` });
    await mustBuild(dir);
    const text = read(dir, 'plugin.js').toString('utf8');
    expect(text).not.toContain(root);
    expect(text).not.toContain(tmpdir());
    expect(text).not.toContain(process.env['HOME'] ?? '/nonexistent-home');
    expect(text).toContain('"production"');
    expect(text.startsWith('"use strict";\n')).toBe(true);
    expect(/[^\x09\x0a\x20-\x7e]/.test(text)).toBe(false);
  });

  it('pins the esbuild version the determinism promise depends on', () => {
    const pkg = JSON.parse(readFileSync(join(sdkDir, 'package.json'), 'utf8')) as { dependencies: Record<string, string> };
    expect(pkg.dependencies['esbuild']).toBe(esbuildVersion);
  });
});

describe('bundle shape', () => {
  it('defines named exports and the members of the default export as global functions', async () => {
    const dir = project({
      'src/index.ts': `export async function getDetails(id: string) { return { id }; }\nexport default { async search() { return 1; } };\n`,
    });
    await mustBuild(dir);
    const global = load(read(dir, 'plugin.js'));
    expect(typeof global['search']).toBe('function');
    expect(typeof global['getDetails']).toBe('function');
    expect(Object.getOwnPropertyDescriptor(global, 'search')).toMatchObject({ writable: true, enumerable: true, configurable: true });
    expect(Object.keys(global).sort()).toEqual(['getDetails', 'search']);
  });

  it('leaves no top-level declarations behind and runs the entry points', async () => {
    const dir = project({ 'src/index.js': `const secret = 1;\nexport default { async search(q) { return secret + q; } };\n` });
    await mustBuild(dir);
    const global = load(read(dir, 'plugin.js'));
    expect(global['secret']).toBeUndefined();
    await expect((global['search'] as (q: number) => Promise<number>)(2)).resolves.toBe(3);
  });

  it('refuses at load time to export one name twice or to replace an existing global', async () => {
    const twice = project({ 'src/index.ts': `export const search = async () => 1;\nexport default { search: async () => 2 };\n` }, baseManifest, 'twice');
    await mustBuild(twice);
    expect(() => load(read(twice, 'plugin.js'))).toThrow(/exported twice/);
    const clash = project({ 'src/index.ts': `export const parseInt = () => 1;\n` }, baseManifest, 'clash');
    await mustBuild(clash);
    expect(() => load(read(clash, 'plugin.js'))).toThrow(/replace an existing global/);
  });

  it('provides the real definePlugin from @golpoaudio/plugin-sdk without pulling in the SDK itself', async () => {
    const dir = project({
      'src/index.ts': `import { definePlugin } from '@golpoaudio/plugin-sdk';\nexport default definePlugin({ apiVersion: '1.0', capabilities: ['search'] }, { async search() { return 7; }, async getDetails() { return 8; } });\n`,
    });
    await mustBuild(dir);
    const text = read(dir, 'plugin.js').toString('utf8');
    expect(text).not.toContain('node:');
    // Nothing of the SDK's Node side is in the bundle: only the run-time module of definePlugin.
    for (const word of ['esbuild', 'HarnessEngine', 'buildPlugin', 'checkDeclaration']) expect(text).not.toContain(word);
    const entries = load(text);
    await expect((entries['search'] as () => Promise<number>)()).resolves.toBe(7);
    expect(Object.keys(entries).sort()).toEqual(['getDetails', 'search']);
  });

  it('takes definePlugin from the /plugin subpath too, as the same module', async () => {
    const dir = project({
      'src/index.ts': `import { definePlugin } from '@golpoaudio/plugin-sdk';\nimport { definePlugin as again } from '@golpoaudio/plugin-sdk/plugin';\nexport default again({ apiVersion: '1.0', capabilities: ['source'] }, { async getDownload() { return { same: definePlugin === again }; } });\n`,
    });
    await mustBuild(dir);
    await expect((load(read(dir, 'plugin.js').toString('utf8'))['getDownload'] as () => Promise<unknown>)()).resolves.toEqual({ same: true });
  });

  it('checks the declaration when the bundle loads (a TypeError the sandbox reports as a runtime error)', async () => {
    const cases: [string, RegExp][] = [
      [`definePlugin({ apiVersion: '1.0', capabilities: ['search'] }, { async search() { return 1; } })`, /missing entry points: getDetails \(search\)/],
      [`definePlugin({ apiVersion: '1.0', capabilities: ['download'] }, {})`, /unknown capability "download"/],
      [`definePlugin({ apiVersion: 'v1', capabilities: [] }, {})`, /apiVersion must be a string like "1.0"/],
      [`definePlugin({ apiVersion: '1.0', capabilities: ['account'] }, {})`, /the account capability needs permissions.signIn/],
      [`definePlugin({ apiVersion: '1.0', capabilities: ['search'], permissions: { signIn: ['a.example.org'] } }, {})`, /permissions.signIn needs the account capability/],
      [`definePlugin({ apiVersion: '1.0', capabilities: ['search', 'search'] }, {})`, /declared twice/],
      [`definePlugin({ async search() {} })`, /apiVersion must be a string/],
    ];
    for (const [index, [call, message]] of cases.entries()) {
      const dir = project({ 'src/index.ts': `import { definePlugin } from '@golpoaudio/plugin-sdk';\nexport default ${call};\n` }, baseManifest, `declaration-${index}`);
      await mustBuild(dir);
      expect(() => load(read(dir, 'plugin.js').toString('utf8'))).toThrow(message);
    }
  });
});

describe('banned imports', () => {
  it('rejects node:fs naming the import, the file and the line', async () => {
    const dir = project({ 'src/index.ts': `import * as fs from 'node:fs';\n\nexport default { async search() { return fs.readFileSync('x'); } };\n` });
    const problems = await problemsOf(dir);
    expect(problems).toHaveLength(1);
    expect(problems[0]).toMatchObject({ code: 'build.banned-import', file: 'src/index.ts', line: 1 });
    expect(problems[0]?.message).toContain('"node:fs"');
  });

  it('rejects bare fs, subpaths and the rest of the built-ins', async () => {
    const names = ['fs', 'fs/promises', 'child_process', 'net', 'http', 'https', 'crypto', 'os', 'path', 'node:test', 'node:sqlite', 'worker_threads'];
    const source = names.map((name, i) => `import m${i} from '${name}';`).join('\n') + `\nexport default { async search() { return [${names.map((_, i) => `m${i}`).join(',')}]; } };\n`;
    const problems = await problemsOf(project({ 'src/index.ts': source }));
    expect(problems.map((p) => p.message.match(/"([^"]+)"/)?.[1])).toEqual(names);
    expect(problems.map((p) => p.line)).toEqual(names.map((_, i) => i + 1));
    expect(new Set(problems.map((p) => p.code))).toEqual(new Set(['build.banned-import']));
  });

  it('covers require, re-exports, dynamic import with a literal and imports inside dependencies', async () => {
    const dir = project({
      'src/index.ts': `export * from 'node:zlib';\nexport default { async search() { return require('node:util'); }, async getDetails() { return import('node:vm'); } };\n`,
      'node_modules/dep/package.json': '{"name":"dep","main":"index.js"}',
      'node_modules/dep/index.js': `const fs = require('fs');\nmodule.exports = fs;\n`,
    });
    const index = join(dir, 'src/index.ts');
    writeFileSync(index, `import dep from 'dep';\n${readFileSync(index, 'utf8')}export { dep };\n`);
    const problems = await problemsOf(dir);
    const summary = problems.map((p) => `${p.file}:${p.line}`);
    expect(summary).toContain('src/index.ts:2');
    expect(summary).toContain('node_modules/dep/index.js:1');
    expect(problems.filter((p) => p.file === 'src/index.ts')).toHaveLength(3);
  });

  it('rejects URL imports and unresolved bare imports with the file and line', async () => {
    const dir = project({
      'src/index.ts': `import a from 'https://cdn.example.org/x.js';\nimport b from 'not-installed-anywhere';\nexport default { async search() { return [a, b]; } };\n`,
    });
    const problems = await problemsOf(dir);
    expect(problems.map((p) => [p.code, p.line])).toEqual([
      ['build.banned-import', 1],
      ['build.unresolved-import', 2],
    ]);
  });

  it('reports non-literal import() and require() but bundles literal dynamic imports', async () => {
    const bad = project({ 'src/index.ts': `export default { async search(name: string) { const m = await import(name); return m + require(name); } };\n` });
    const problems = await problemsOf(bad);
    expect(problems.map((p) => [p.code, p.line])).toEqual([
      ['build.dynamic-import', 1],
      ['build.dynamic-import', 1],
    ]);
    const good = project(
      { 'src/index.ts': `export default { async search() { const m = await import('./lazy.js'); return m.value; } };\n`, 'src/lazy.ts': `export const value = 5;\n` },
      baseManifest,
      'literal',
    );
    await mustBuild(good);
    const text = read(good, 'plugin.js').toString('utf8');
    expect(text).not.toMatch(/\bimport\s*\(/);
    await expect((load(text)['search'] as () => Promise<number>)()).resolves.toBe(5);
  });

  it('reports every problem of every kind in one pass, in a stable order', async () => {
    const dir = project({
      'src/index.ts': `import 'node:fs';\nimport './other.js';\nexport default { async search() { return eval('1'); } };\n`,
      'src/other.ts': `import 'child_process';\nexport const x = new Function('return 1');\n`,
    });
    const problems = await problemsOf(dir);
    expect(problems.map((p) => `${p.code} ${p.file}:${p.line}`)).toEqual([
      'build.banned-import src/index.ts:1',
      'build.eval src/index.ts:3',
      'build.banned-import src/other.ts:1',
      'build.eval src/other.ts:2',
    ]);
  });

  it('classifies specifiers', () => {
    for (const ok of ['./x.js', '../x', 'lodash', '@scope/pkg', '/abs/path.js', 'fs/', 'events/']) {
      expect(bannedSpecifierReason(ok), ok).toBeUndefined();
    }
    for (const banned of ['fs', 'node:fs', 'node:made-up', 'fs/promises', 'https://x.test/a.js', 'data:text/javascript,1', 'npm:left-pad', 'bun:sqlite', 'file:///x.js']) {
      expect(bannedSpecifierReason(banned), banned).toBeDefined();
    }
  });
});

describe('eval and Function checks', () => {
  const found = (source: string): number[] => scanSource(source).evalUses.map((u) => u.line);

  it('detects direct, indirect and global eval and the Function constructor', () => {
    const cases: [string, string][] = [
      ['direct call', `eval("1")`],
      ['indirect comma call', `(0, eval)("1")`],
      ['alias', `const e = eval; e("1")`],
      ['globalThis.eval', `globalThis.eval("1")`],
      ['window.eval', `window.eval("1")`],
      ['self?.eval', `self?.eval("1")`],
      ['computed global', `window["eval"]("1")`],
      ['computed with escapes', `globalThis["ev\\u0061l"]("1")`],
      ['escaped identifier', `ev\\u0061l("1")`],
      ['new Function', `new Function("return 1")`],
      ['Function call', `Function("return 1")()`],
      ['globalThis.Function', `new globalThis.Function("x")`],
      ['constructor chain', `(() => {}).constructor.constructor("return 1")`],
      ['string timer', `setTimeout("work()", 10)`],
      ['template timer', 'setInterval(`work()`, 10)'],
      ['inside a template substitution', 'const t = `${eval("1")}`'],
      ['inside a function body after a regex', `const r = /x/g; function f() { return eval(r) }`],
    ];
    for (const [name, source] of cases) expect(found(`\n${source}`), name).toEqual([2]);
  });

  it('does not flag strings, comments, regular expressions, properties or types', () => {
    const cases: [string, string][] = [
      ['string', `const s = 'eval(1) and new Function("x")';`],
      ['double quoted string', `const s = "eval('1')";`],
      ['template text', 'const s = `eval(1) new Function(2)`;'],
      ['line comment', `// eval("1")\nconst a = 1;`],
      ['block comment', `/* new Function("x") */ const a = 1;`],
      ['regular expression', `const r = /eval\\(/;`],
      ['member of an own object', `const o = { eval() { return 1; } }; o.eval();`],
      ['property key', `const o = { eval: 1, Function: 2 };`],
      ['class method', `class A { eval() { return 1; } static Function() { return 2; } }`],
      ['type annotation', `let f: Function | undefined; function g(cb: Function) { return cb; }`],
      ['Function.prototype', `const c = Function.prototype.call;`],
      ['function timer', `setTimeout(() => 1, 10); setTimeout(fn, 10);`],
      ['property named setTimeout', `obj.setTimeout("x");`],
      ['private name', `class A { #eval = 1; m() { return this.#eval; } }`],
      ['import and require with literals', `import x from 'y'; const z = require('z'); void import('w');`],
    ];
    for (const [name, source] of cases) expect(found(source), name).toEqual([]);
  });

  it('flags eval in a dependency and reports the node_modules file', async () => {
    const dir = project({
      'src/index.ts': `import { run } from 'evil';\nexport default { async search() { return run(); } };\n`,
      'node_modules/evil/package.json': '{"name":"evil","main":"index.js"}',
      'node_modules/evil/index.js': `exports.run = function () {\n  return Function('return this')();\n};\n`,
    });
    const problems = await problemsOf(dir);
    expect(problems).toHaveLength(1);
    expect(problems[0]).toMatchObject({ code: 'build.eval', file: 'node_modules/evil/index.js', line: 2 });
  });

  it('does not fail a build whose strings and comments mention eval', async () => {
    const dir = project({
      'src/index.ts': `// never call eval("x") or new Function("y")\nexport default { async search() { return 'eval(1)'; } };\n`,
    });
    await mustBuild(dir);
  });
});

describe('size limit', () => {
  const limit = getLimits().package.maxPackageBytes;
  const withPadding = (padding: number) => ({
    'src/index.ts': `export default { async search() { return '${'x'.repeat(padding)}'; } };\n`,
  });

  it('comes from policy/limits.json and is 5 MB', () => {
    expect(limit).toBe(5 * 1024 * 1024);
  });

  it('accepts a bundle of exactly the limit and rejects one byte more with both sizes', async () => {
    const probe = project(withPadding(0), baseManifest, 'probe');
    const base = (await mustBuild(probe)).bytes;
    const exact = project(withPadding(limit - base), baseManifest, 'exact');
    const ok = await mustBuild(exact);
    expect(ok.bytes).toBe(limit);
    expect(read(exact, 'plugin.js')).toHaveLength(limit);

    const over = project(withPadding(limit - base + 1), baseManifest, 'over');
    const problems = await problemsOf(over);
    expect(problems).toHaveLength(1);
    expect(problems[0]?.code).toBe('package.too-large');
    expect(problems[0]?.message).toContain(String(limit + 1));
    expect(problems[0]?.message).toContain(String(limit));
    expect(problems[0]?.message).toContain('5 MB');
    expect(existsSync(join(over, 'plugin.js'))).toBe(false);
    expect(manifestOf(over)['bundle']).toEqual({ file: 'plugin.js', sha256: '' });
  });
});

describe('manifest update', () => {
  it('writes the hash of the exact bytes and keeps every other member and the key order', async () => {
    const manifest = { ...baseManifest, 'x-extra': { b: 1, a: [true, null] }, bundle: { file: 'plugin.js', sha256: '' } };
    const dir = project(undefined, manifest);
    const result = await mustBuild(dir);
    const bytes = read(dir, 'plugin.js');
    expect(result.sha256).toBe(sha256Hex(bytes));
    const updated = manifestOf(dir);
    expect(updated['bundle']).toEqual({ file: 'plugin.js', sha256: sha256Hex(bytes) });
    expect(Object.keys(updated)).toEqual(Object.keys(manifest));
    expect({ ...updated, bundle: undefined }).toEqual({ ...manifest, bundle: undefined });
    expect(read(dir, 'manifest.json').toString('utf8')).toBe(`${JSON.stringify(updated, null, 2)}\n`);
  });

  it('accepts a manifest with no sha256 yet and adds it', async () => {
    const dir = project(undefined, { ...baseManifest, bundle: { file: 'plugin.js' } });
    await mustBuild(dir);
    expect((manifestOf(dir)['bundle'] as { sha256: string }).sha256).toMatch(/^[0-9a-f]{64}$/);
  });

  it('leaves an up-to-date manifest byte for byte alone, whatever its formatting', async () => {
    const dir = project();
    const first = await mustBuild(dir);
    const tabbed = `${JSON.stringify(manifestOf(dir), null, '\t')}\n`;
    writeFileSync(join(dir, 'manifest.json'), tabbed);
    const second = await mustBuild(dir);
    expect(second).toMatchObject({ manifestChanged: false, bundleChanged: false, sha256: first.sha256 });
    expect(read(dir, 'manifest.json').toString('utf8')).toBe(tabbed);
  });

  it('replaces a stale hash and a stale bundle', async () => {
    const dir = project(undefined, { ...baseManifest, bundle: { file: 'plugin.js', sha256: 'a'.repeat(64) } });
    writeFileSync(join(dir, 'plugin.js'), 'old');
    const result = await mustBuild(dir);
    expect(result).toMatchObject({ manifestChanged: true, bundleChanged: true });
    expect(manifestOf(dir)['bundle']).toEqual({ file: 'plugin.js', sha256: result.sha256 });
  });

  it('--out names the bundle and updates bundle.file', async () => {
    const dir = project();
    const result = await mustBuild(dir, { outFile: 'code.js' });
    expect(result.bundleFile).toBe('code.js');
    expect(manifestOf(dir)['bundle']).toEqual({ file: 'code.js', sha256: sha256Hex(read(dir, 'code.js')) });
    expect(existsSync(join(dir, 'plugin.js'))).toBe(false);
  });

  it('refuses bundle names that are not plain files beside the manifest', async () => {
    for (const file of ['../plugin.js', 'sub/plugin.js', 'manifest.json', 'signature', '', '.', 'C:plugin.js']) {
      const dir = project(undefined, { ...baseManifest, bundle: { file, sha256: '' } }, `name-${Math.abs(file.length)}-${file.replace(/\W/g, '_')}`);
      const result = await build(dir);
      expect(result.ok, file).toBe(false);
    }
  });

  it('works on a manifest path as well as a directory, and rejects a bundle file that is a source file', async () => {
    const dir = project();
    expect((await buildPlugin({ target: join(dir, 'manifest.json') }, root)).ok).toBe(true);
    const clash = project({ 'plugin.js': GOOD_SOURCE }, baseManifest, 'clash');
    const problems = await problemsOf(clash, { entry: join(clash, 'plugin.js') });
    expect(problems[0]?.code).toBe('build.output-is-source');
    expect(read(clash, 'plugin.js').toString('utf8')).toBe(GOOD_SOURCE);
  });
});

describe('failure changes nothing', () => {
  const listing = (dir: string): string[] => readdirSync(dir, { recursive: true }).map(String).sort();

  it('a failing build leaves an existing bundle, the manifest and the directory untouched', async () => {
    const dir = project();
    await mustBuild(dir);
    writeFileSync(join(dir, 'src/index.ts'), `import 'node:fs';\n${GOOD_SOURCE}`);
    const bundle = read(dir, 'plugin.js');
    const manifest = read(dir, 'manifest.json');
    const before = listing(dir);
    expect((await build(dir)).ok).toBe(false);
    expect(read(dir, 'plugin.js').equals(bundle)).toBe(true);
    expect(read(dir, 'manifest.json').equals(manifest)).toBe(true);
    expect(listing(dir)).toEqual(before);
  });

  it('a syntax error fails with the file and line and writes nothing', async () => {
    const dir = project({ 'src/index.ts': `export default {\n  async search( {\n};\n` });
    const problems = await problemsOf(dir);
    expect(problems[0]).toMatchObject({ code: 'build.error', file: 'src/index.ts', line: 3 });
    expect(existsSync(join(dir, 'plugin.js'))).toBe(false);
  });

  it('a build that cannot write rolls back and leaves no temporary files', async () => {
    const dir = project();
    chmodSync(dir, 0o555);
    try {
      const result = await build(dir);
      // Running as root, a read-only directory is still writable; only assert when it is not.
      if (!result.ok) {
        expect(listing(dir).filter((f) => f.endsWith('.tmp'))).toEqual([]);
        expect(existsSync(join(dir, 'plugin.js'))).toBe(false);
        expect(manifestOf(dir)['bundle']).toEqual({ file: 'plugin.js', sha256: '' });
      }
    } finally {
      chmodSync(dir, 0o755);
    }
  });

  it('refuses to write through a symbolic link', async () => {
    const dir = project();
    writeFileSync(join(root, 'elsewhere.js'), 'precious');
    symlinkSync(join(root, 'elsewhere.js'), join(dir, 'plugin.js'));
    const problems = await problemsOf(dir);
    expect(problems.some((p) => p.code === 'build.output-not-regular')).toBe(true);
    expect(readFileSync(join(root, 'elsewhere.js'), 'utf8')).toBe('precious');
  });
});

describe('manifest checks', () => {
  it('refuses to build an invalid manifest with the validator codes and writes nothing', async () => {
    const { version: _version, ...withoutVersion } = baseManifest;
    void _version;
    const dir = project(undefined, { ...withoutVersion, id: 'My Plugin' });
    const problems = await problemsOf(dir);
    expect(problems.map((p) => p.code).sort()).toEqual(['manifest.invalid-field', 'manifest.missing-field']);
    expect(existsSync(join(dir, 'plugin.js'))).toBe(false);
  });

  it('reports a missing or unreadable manifest and a missing entry file', async () => {
    const none = join(root, 'empty');
    mkdirSync(none);
    expect((await problemsOf(none))[0]?.code).toBe('package.unreadable');
    const noEntry = project({}, baseManifest, 'noentry');
    expect((await problemsOf(noEntry))[0]?.code).toBe('build.no-entry');
  });
});

describe('sources', () => {
  it('builds a TypeScript entry (types erased) and a JavaScript entry alike', async () => {
    const ts = project({ 'src/index.ts': `interface Q { text: string }\nexport default { async search(q: Q): Promise<string> { return q.text; } };\n` }, baseManifest, 'ts');
    const js = project({ 'src/index.js': `export default { async search(q) { return q.text; } };\n` }, baseManifest, 'js');
    await mustBuild(ts);
    await mustBuild(js);
    for (const dir of [ts, js]) {
      await expect((load(read(dir, 'plugin.js'))['search'] as (q: { text: string }) => Promise<string>)({ text: 'hi' })).resolves.toBe('hi');
    }
  });

  it('finds index.js beside the manifest and honours --entry', async () => {
    const flat = project({ 'index.js': `export const search = async () => 'flat';\n` }, baseManifest, 'flat');
    await mustBuild(flat);
    expect(load(read(flat, 'plugin.js'))['search']).toBeTypeOf('function');
    const custom = project({ 'lib/main.ts': `export const getDetails = async () => 'custom';\n` }, baseManifest, 'custom');
    await mustBuild(custom, { entry: join(custom, 'lib/main.ts') });
    expect(load(read(custom, 'plugin.js'))['getDetails']).toBeTypeOf('function');
  });

  it('bundles dependencies from node_modules (CommonJS main and ESM exports)', async () => {
    const dir = project({
      'src/index.ts': `import { cjs } from 'cjs-dep';\nimport { esm } from 'esm-dep';\nexport default { async search() { return cjs() + esm(); } };\n`,
      'node_modules/cjs-dep/package.json': '{"name":"cjs-dep","main":"lib.js"}',
      'node_modules/cjs-dep/lib.js': `exports.cjs = function () { return 'c'; };\n`,
      'node_modules/esm-dep/package.json': '{"name":"esm-dep","type":"module","exports":{".":{"import":"./index.js"}}}',
      'node_modules/esm-dep/index.js': `export const esm = () => 'e';\n`,
    });
    await mustBuild(dir);
    const text = read(dir, 'plugin.js').toString('utf8');
    expect(text).toContain('// node_modules/cjs-dep/lib.js');
    expect(text).not.toMatch(/\brequire\(/);
    await expect((load(text)['search'] as () => Promise<string>)()).resolves.toBe('ce');
  });

  it('applies the fixed target: modern syntax the sandbox lacks is lowered', async () => {
    const dir = project({ 'src/index.ts': `export default { async search(o?: { a?: { b?: number } }) { return o?.a?.b ?? (2 ** 3); } };\n` });
    await mustBuild(dir);
    const text = read(dir, 'plugin.js').toString('utf8');
    expect(text).toContain('?.');
    expect(text).toContain('**'); // ES2020 has both; ES2022+ syntax such as class fields would be lowered
    const fields = project({ 'src/index.ts': `class A { x = 1; static y = 2; #z = 3; z() { return this.#z; } }\nexport default { async search() { return new A().z(); } };\n` }, baseManifest, 'fields');
    await mustBuild(fields);
    expect(read(fields, 'plugin.js').toString('utf8')).not.toMatch(/^\s*static y = 2/m);
  });
});

describe('command line', () => {
  it('builds through runAsync and prints the file, size and hash', async () => {
    const dir = project();
    const io = capture();
    expect(await runAsync(['build', dir], io, { cwd: root, env: {} })).toBe(0);
    expect(io.stdout).toContain('built plugin.js');
    expect(io.stdout).toContain(sha256Hex(read(dir, 'plugin.js')));
    expect(io.stderr).toBe('');
  });

  it('fails with exit 1 and one line per problem on stderr', async () => {
    const dir = project({ 'src/index.ts': `import 'node:fs';\nimport 'node:net';\n${GOOD_SOURCE}` });
    const io = capture();
    expect(await runAsync(['build', dir], io, { cwd: root, env: {} })).toBe(1);
    expect(io.stdout).toBe('');
    expect(io.stderr).toContain('build failed: 2 problems');
    expect(io.stderr).toContain('src/index.ts:1:');
    expect(io.stderr).toContain('src/index.ts:2:');
  });

  it('uses the current directory by default and relative --entry/--out', async () => {
    const dir = project({ 'lib/main.js': GOOD_SOURCE });
    const io = capture();
    expect(await runAsync(['build', '--entry', 'lib/main.js', '--out=code.js'], io, { cwd: dir, env: {} })).toBe(0);
    expect(existsSync(join(dir, 'code.js'))).toBe(true);
  });

  it('exits 2 for usage mistakes and shows help', async () => {
    const io = capture();
    expect(await runAsync(['build', '--frobnicate'], io, { cwd: root, env: {} })).toBe(2);
    expect(await runAsync(['build', 'a', 'b'], io, { cwd: root, env: {} })).toBe(2);
    expect(await runAsync(['build', '--entry'], io, { cwd: root, env: {} })).toBe(2);
    const help = capture();
    expect(await runAsync(['build', '--help'], help)).toBe(0);
    expect(help.stdout).toContain('Usage: golpo-plugin build');
  });

  it('is listed as implemented, and the synchronous run() points at runAsync', () => {
    const io = capture();
    expect(run(['--help'], io)).toBe(0);
    expect(io.stdout).toMatch(/\n {2}build\n/);
    const sync = capture();
    expect(run(['build'], sync)).toBe(2);
    expect(sync.stderr).toContain('runAsync');
  });
});

describe('signatures', () => {
  it('build output satisfies sign, and a rebuild that changes the bundle warns about the stale signature', async () => {
    const dir = project();
    expect((await mustBuild(dir)).warnings).toEqual([]);
    const key = join(root, 'dev.key');
    expect(run(['keygen', '--out', key], capture(), { cwd: root, env: {} })).toBe(0);
    const signed = capture();
    expect(run(['sign', dir, '--key', key], signed, { cwd: root, env: {} })).toBe(0);
    expect(existsSync(join(dir, 'signature'))).toBe(true);
    // Unchanged sources: nothing changes and there is nothing to warn about.
    expect((await mustBuild(dir)).warnings).toEqual([]);

    writeFileSync(join(dir, 'src/index.ts'), `${GOOD_SOURCE}export const more = 1;\n`);
    const signature = read(dir, 'signature');
    const result = await mustBuild(dir);
    expect(result.warnings.join('\n')).toContain('golpo-plugin sign');
    // The build never deletes or forges a signature; sign again fixes it.
    expect(read(dir, 'signature').equals(signature)).toBe(true);
    expect(run(['sign', dir, '--key', key], capture(), { cwd: root, env: {} })).toBe(0);
  });
});

describe('the committed sdk-built sample', () => {
  const sample = join(sdkDir, 'test/fixtures/sdk-built');

  it('is current: rebuilding its sources gives its committed manifest and plugin.js', async () => {
    if (process.env['GOLPO_WRITE_SDK_BUILT'] === '1') {
      await mustBuild(sample);
      return;
    }
    const copy = join(root, 'sample');
    cpSync(sample, copy, { recursive: true });
    await mustBuild(copy);
    for (const file of ['plugin.js', 'manifest.json']) {
      expect(read(copy, file).equals(readFileSync(join(sample, file))), `${file} is stale: run npm run fixtures:sdk-built`).toBe(true);
    }
    expect(manifestOf(sample)['bundle']).toEqual({ file: 'plugin.js', sha256: sha256Hex(readFileSync(join(sample, 'plugin.js'))) });
  });
});
