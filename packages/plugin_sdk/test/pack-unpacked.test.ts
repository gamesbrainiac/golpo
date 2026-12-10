// `golpo-plugin pack --unpacked [--sign]` and `verify <directory>` (REF-119): the unpacked form is the
// packed form's files as plain files, verified by the same checks in the same order with the app's
// codes. The expected verdicts for hostile directories come from the fixture set the Dart tests use
// (packages/golpo_plugin_host/test/fixtures/unpacked/unpacked.json); nothing is retyped here.
import { createHash } from 'node:crypto';
import { chmodSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, symlinkSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { type Output, run } from '../src/cli.js';
import { getLimits } from '../src/policy/limits.js';
import { verifyDirectory } from '../src/package/unpacked.js';
import { readZipEntries } from './support/zip.js';

const posixOnly = process.platform === 'win32';
const PACKAGES = fileURLToPath(new URL('../../golpo_plugin_host/test/fixtures/packages/', import.meta.url));
const UNPACKED = fileURLToPath(new URL('../../golpo_plugin_host/test/fixtures/unpacked/', import.meta.url));

const sha256Hex = (bytes: Uint8Array | string): string => createHash('sha256').update(bytes).digest('hex');
const jsonOf = (path: string): Record<string, unknown> => JSON.parse(readFileSync(path, 'utf8')) as Record<string, unknown>;

let dir: string;
beforeEach(() => {
  dir = mkdtempSync(join(tmpdir(), 'golpo-unpacked-test-'));
});
afterEach(() => {
  rmSync(dir, { recursive: true, force: true });
});

interface CliResult {
  readonly code: number;
  readonly out: string;
  readonly err: string;
  readonly all: string;
}

function cli(args: string[], env: Record<string, string> = {}, cwd = dir): CliResult {
  let out = '';
  let err = '';
  const io: Output = { out: (t) => (out += t), err: (t) => (err += t) };
  const code = run(args, io, { env, cwd });
  return { code, out, err, all: out + err };
}

const BUNDLE = Buffer.from('"use strict";\nglobalThis.search = async () => ({ items: [], nextPage: null });\n');
const PNG = Buffer.concat([Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]), Buffer.alloc(32, 7)]);

interface ProjectOptions {
  readonly icon?: Buffer;
  readonly manifest?: Record<string, unknown>;
  /** Leave the hashes out of the manifest (a plugin that was never built). */
  readonly noHashes?: boolean;
  readonly name?: string;
}

/** A built plugin directory, ready to pack. */
function project(options: ProjectOptions = {}): string {
  const pkg = join(dir, options.name ?? 'plugin');
  mkdirSync(pkg, { recursive: true });
  writeFileSync(join(pkg, 'plugin.js'), BUNDLE);
  if (options.icon !== undefined) writeFileSync(join(pkg, 'icon.png'), options.icon);
  const hash = (bytes: Buffer): Record<string, string> => (options.noHashes === true ? {} : { sha256: sha256Hex(bytes) });
  const manifest = {
    id: 'org.example.unpacked',
    name: 'Unpacked Test',
    version: '1.2.3',
    author: { name: 'Example Author' },
    description: 'A plugin to pack.',
    apiVersion: '1.0',
    capabilities: ['search'],
    permissions: { network: ['example.org'], secureStorage: false },
    bundle: { file: 'plugin.js', ...hash(BUNDLE) },
    ...(options.icon === undefined ? {} : { icon: { file: 'icon.png', ...hash(options.icon) } }),
    ...options.manifest,
  };
  writeFileSync(join(pkg, 'manifest.json'), `${JSON.stringify(manifest, null, 2)}\n`);
  return pkg;
}

/** A key file made by the CLI's own keygen; returns its path and key id. */
function keygen(name: string): { path: string; keyId: string; pem: string } {
  const path = join(dir, name);
  const r = cli(['keygen', '--out', path]);
  expect(r.code, r.all).toBe(0);
  const keyId = /key id: (\S+)/.exec(r.out)?.[1];
  expect(keyId).toBeDefined();
  return { path, keyId: keyId as string, pem: readFileSync(path, 'utf8') };
}

const codesOf = (text: string): string[] => [...text.matchAll(/^ {2}([a-z]+\.[a-z-]+) /gm)].map((m) => m[1] as string);
const filesIn = (path: string): string[] => readdirSync(path).sort();
const read = (...parts: string[]): Buffer => readFileSync(join(...parts));

describe('pack --unpacked', () => {
  it('writes manifest.json and the bundle, the manifest carrying the bundle hash, and verify accepts it', () => {
    const pkg = project();
    const r = cli(['pack', pkg, '--unpacked', '--out', 'out']);
    expect(r.code, r.all).toBe(0);
    expect(r.out).toContain('wrote unpacked package');
    expect(r.out).toContain(sha256Hex(BUNDLE));
    expect(filesIn(join(dir, 'out'))).toEqual(['manifest.json', 'plugin.js']);
    const manifest = jsonOf(join(dir, 'out/manifest.json')) as { bundle: { file: string; sha256: string } };
    expect(manifest.bundle.sha256).toBe(sha256Hex(read(dir, 'out/plugin.js')));
    const v = cli(['verify', 'out', '--allow-unsigned']);
    expect(v.code, v.all).toBe(0);
    expect(v.out).toContain('valid (org.example.unpacked 1.2.3)');
  });

  it('includes the icon and verifies it', () => {
    const pkg = project({ icon: PNG });
    expect(cli(['pack', pkg, '--unpacked', '--out', 'out']).code).toBe(0);
    expect(filesIn(join(dir, 'out'))).toEqual(['icon.png', 'manifest.json', 'plugin.js']);
    const v = cli(['verify', 'out', '--allow-unsigned']);
    expect(v.code, v.all).toBe(0);
    expect(v.out).toContain(`icon: icon.png, ${PNG.length} bytes, sha256 ${sha256Hex(PNG)}`);
  });

  it('warns about an unsigned package unless --allow-unsigned, and exits 0 either way', () => {
    const pkg = project();
    const r = cli(['pack', pkg, '--unpacked', '--out', 'a']);
    expect(r.code).toBe(0);
    expect(r.err).toContain('unsigned');
    const quiet = cli(['pack', pkg, '--unpacked', '--out', 'b', '--allow-unsigned']);
    expect(quiet.code).toBe(0);
    expect(quiet.err).toBe('');
  });

  it('has exactly the bytes of the files in the packed form, unsigned and with an icon', () => {
    const pkg = project({ icon: PNG });
    expect(cli(['pack', pkg, '--out', 'plugin.golpo', '--allow-unsigned']).code).toBe(0);
    expect(cli(['pack', pkg, '--unpacked', '--out', 'out', '--allow-unsigned']).code).toBe(0);
    const entries = readZipEntries(read(dir, 'plugin.golpo'));
    expect([...entries.keys()].sort()).toEqual(filesIn(join(dir, 'out')));
    for (const [name, bytes] of entries) expect(read(dir, 'out', name).equals(bytes), name).toBe(true);
  });

  it('fills a missing bundle and icon hash; a wrong declared hash is an error, never overwritten', () => {
    const pkg = project({ icon: PNG, noHashes: true });
    // The packed form refuses it (hash-missing); the unpacked form fills the hashes in.
    expect(codesOf(cli(['pack', pkg, '--out', 'x.golpo']).err)).toEqual(['package.hash-missing', 'package.hash-missing']);
    const r = cli(['pack', pkg, '--unpacked', '--out', 'out', '--allow-unsigned']);
    expect(r.code, r.all).toBe(0);
    const manifest = jsonOf(join(dir, 'out/manifest.json')) as { bundle: { sha256: string }; icon: { sha256: string } };
    expect(manifest.bundle.sha256).toBe(sha256Hex(BUNDLE));
    expect(manifest.icon.sha256).toBe(sha256Hex(PNG));
    // The project's own manifest is not touched.
    expect(jsonOf(join(pkg, 'manifest.json'))['bundle']).toEqual({ file: 'plugin.js' });

    const stale = project({ name: 'stale', manifest: { bundle: { file: 'plugin.js', sha256: sha256Hex('old') } } });
    const bad = cli(['pack', stale, '--unpacked', '--out', 'out2']);
    expect(bad.code).toBe(1);
    expect(codesOf(bad.err)).toEqual(['package.hash-mismatch']);
    expect(() => readdirSync(join(dir, 'out2'))).toThrow();
  });

  it('needs --out, a new or empty directory, and never replaces or deletes anything', () => {
    const pkg = project();
    const noOut = cli(['pack', pkg, '--unpacked']);
    expect(noOut.code).toBe(2);
    expect(noOut.err).toContain('--unpacked needs --out');

    // Empty existing directory: used.
    mkdirSync(join(dir, 'empty'));
    expect(cli(['pack', pkg, '--unpacked', '--out', 'empty', '--allow-unsigned']).code).toBe(0);
    expect(filesIn(join(dir, 'empty'))).toEqual(['manifest.json', 'plugin.js']);

    // Non-empty directory (even a previous output of the same plugin): refused, untouched.
    const again = cli(['pack', pkg, '--unpacked', '--out', 'empty', '--allow-unsigned']);
    expect(again.code).toBe(1);
    expect(codesOf(again.err)).toEqual(['package.unreadable']);
    expect(again.err).toContain('not empty');
    mkdirSync(join(dir, 'busy'));
    writeFileSync(join(dir, 'busy/keep.txt'), 'mine');
    expect(cli(['pack', pkg, '--unpacked', '--out', 'busy']).code).toBe(1);
    expect(filesIn(join(dir, 'busy'))).toEqual(['keep.txt']);
    expect(read(dir, 'busy/keep.txt').toString()).toBe('mine');

    // A file, a missing parent: refused.
    writeFileSync(join(dir, 'afile'), 'x');
    expect(cli(['pack', pkg, '--unpacked', '--out', 'afile']).code).toBe(1);
    expect(cli(['pack', pkg, '--unpacked', '--out', 'no/such/parent']).code).toBe(1);
    // Packing into the plugin directory itself is refused (it is not empty).
    expect(cli(['pack', pkg, '--unpacked', '--out', pkg]).code).toBe(1);
    expect(filesIn(pkg)).toEqual(['manifest.json', 'plugin.js']);
  });

  it.skipIf(posixOnly)('refuses a symlink as the output directory', () => {
    const pkg = project();
    mkdirSync(join(dir, 'real'));
    symlinkSync(join(dir, 'real'), join(dir, 'link'));
    expect(cli(['pack', pkg, '--unpacked', '--out', 'link']).code).toBe(1);
    expect(filesIn(join(dir, 'real'))).toEqual([]);
  });

  it('a failed run leaves no output directory and no temporary directory', () => {
    const pkg = project({ manifest: { capabilities: ['nonsense'] } });
    const r = cli(['pack', pkg, '--unpacked', '--out', 'out']);
    expect(r.code).toBe(1);
    expect(r.err).toContain('nothing was written');
    expect(filesIn(dir)).toEqual(['plugin']);
  });

  it('refuses a missing manifest, a missing bundle and a symlinked bundle', () => {
    const empty = join(dir, 'empty-project');
    mkdirSync(empty);
    expect(codesOf(cli(['pack', empty, '--unpacked', '--out', 'o1']).err)).toEqual(['package.unreadable']);
    const pkg = project();
    rmSync(join(pkg, 'plugin.js'));
    expect(codesOf(cli(['pack', pkg, '--unpacked', '--out', 'o2']).err)).toEqual(['package.bundle-missing']);
    if (posixOnly) return;
    writeFileSync(join(dir, 'elsewhere.js'), BUNDLE);
    symlinkSync(join(dir, 'elsewhere.js'), join(pkg, 'plugin.js'));
    expect(codesOf(cli(['pack', pkg, '--unpacked', '--out', 'o3']).err)).toEqual(['package.unsafe-path']);
    expect(filesIn(dir).filter((n) => n.startsWith('o'))).toEqual([]);
  });
});

describe('the bundle and icon names must be flat relative file names', () => {
  const BAD_BUNDLES = [
    '../plugin.js',
    'sub/plugin.js',
    'sub\\plugin.js',
    '/etc/plugin.js',
    'C:\\plugin.js',
    'C:plugin.js',
    '..',
    '.hidden.js',
    'plugin.js\u0000.js',
    'plugin\n.js',
    'https://example.org/plugin.js',
    '//example.org/plugin.js',
    'plugin%2e.js',
    'plugin.js?x=1',
    'plugin.js#frag',
    'plugin.txt',
    'manifest.json',
    'signature',
    '',
    `${'a'.repeat(300)}.js`,
  ];
  it.each(BAD_BUNDLES.map((name) => [JSON.stringify(name), name] as const))('refuses the bundle name %s in both forms', (_label, name) => {
    const pkg = project({ manifest: { bundle: { file: name, sha256: sha256Hex(BUNDLE) } } });
    for (const args of [['--unpacked', '--out', 'out'], ['--out', 'out.golpo']]) {
      const r = cli(['pack', pkg, ...args]);
      expect(r.code, `${args.join(' ')}: ${r.all}`).toBe(1);
      expect(codesOf(r.err)[0], r.err).toMatch(/^package\.bundle-path-invalid$|^manifest\./);
    }
    expect(filesIn(dir).filter((n) => n.startsWith('out'))).toEqual([]);
    // verify on a directory holding that manifest reports the same code.
    const target = join(dir, 'served');
    mkdirSync(target);
    writeFileSync(join(target, 'manifest.json'), read(pkg, 'manifest.json'));
    const v = cli(['verify', 'served', '--allow-unsigned']);
    expect(v.code).toBe(1);
    expect(codesOf(v.out)[0]).toMatch(/^package\.bundle-path-invalid$|^manifest\./);
  });

  it('names the app code package.bundle-path-invalid for a path in the bundle name', () => {
    const pkg = project({ manifest: { bundle: { file: '../plugin.js', sha256: sha256Hex(BUNDLE) } } });
    expect(codesOf(cli(['pack', pkg, '--unpacked', '--out', 'out']).err)).toEqual(['package.bundle-path-invalid']);
  });

  it('refuses an icon name that is not a flat file name with manifest.invalid-field', () => {
    for (const name of ['../icon.png', 'a/icon.png', '/icon.png', '.icon.png', 'icon.gif', 'plugin.js']) {
      const pkg = project({ icon: PNG, manifest: { icon: { file: name, sha256: sha256Hex(PNG) } } });
      const r = cli(['pack', pkg, '--unpacked', '--out', 'out']);
      expect(codesOf(r.err), name).toEqual(['manifest.invalid-field']);
      rmSync(pkg, { recursive: true });
    }
  });
});

describe('pack --sign', () => {
  it('signs the unpacked output: a signature file, keyId in the manifest, verify names the key and the hash', () => {
    const key = keygen('dev.key');
    const pkg = project({ icon: PNG });
    const r = cli(['pack', pkg, '--unpacked', '--sign', '--key', key.path, '--out', 'out']);
    expect(r.code, r.all).toBe(0);
    expect(r.err).toBe('');
    expect(r.out).toContain(`signed by key id: ${key.keyId}`);
    expect(filesIn(join(dir, 'out'))).toEqual(['icon.png', 'manifest.json', 'plugin.js', 'signature']);
    expect(jsonOf(join(dir, 'out/manifest.json'))['keyId']).toBe(key.keyId);
    const v = cli(['verify', 'out']);
    expect(v.code, v.all).toBe(0);
    expect(v.out).toContain(`signed by key id: ${key.keyId}`);
    expect(v.out).toContain(sha256Hex(BUNDLE));
  });

  it('gives the bytes of a package signed with `sign`, for the unpacked and the packed form', () => {
    const key = keygen('dev.key');
    const pkg = project({ icon: PNG });
    expect(cli(['pack', pkg, '--out', 'plain.golpo', '--allow-unsigned']).code).toBe(0);
    expect(cli(['sign', 'plain.golpo', '--key', key.path]).code).toBe(0);
    expect(cli(['pack', pkg, '--unpacked', '--sign', '--key', key.path, '--out', 'out']).code).toBe(0);
    expect(cli(['pack', pkg, '--sign', '--key', key.path, '--out', 'signed.golpo']).code).toBe(0);
    const reference = readZipEntries(read(dir, 'plain.golpo'));
    expect(read(dir, 'signed.golpo').equals(read(dir, 'plain.golpo'))).toBe(true);
    expect([...reference.keys()].sort()).toEqual(filesIn(join(dir, 'out')));
    for (const [name, bytes] of reference) expect(read(dir, 'out', name).equals(bytes), name).toBe(true);
    // And `sign <dir>` on a copy of the unpacked output of the unsigned project agrees too.
    expect(cli(['pack', pkg, '--unpacked', '--out', 'unsigned-out', '--allow-unsigned']).code).toBe(0);
    expect(cli(['sign', 'unsigned-out', '--key', key.path]).code).toBe(0);
    for (const name of filesIn(join(dir, 'out'))) expect(read(dir, 'unsigned-out', name).equals(read(dir, 'out', name)), name).toBe(true);
  });

  it('takes the key from GOLPO_PLUGIN_KEY, and refuses two sources or none', () => {
    const key = keygen('dev.key');
    const pkg = project();
    expect(cli(['pack', pkg, '--unpacked', '--sign', '--out', 'a'], { GOLPO_PLUGIN_KEY: key.pem }).code).toBe(0);
    expect(jsonOf(join(dir, 'a/manifest.json'))['keyId']).toBe(key.keyId);
    const both = cli(['pack', pkg, '--unpacked', '--sign', '--key', key.path, '--out', 'b'], { GOLPO_PLUGIN_KEY: key.pem });
    expect(both.code).toBe(1);
    const none = cli(['pack', pkg, '--unpacked', '--sign', '--out', 'c']);
    expect(none.code).toBe(1);
    expect(none.err).toContain('GOLPO_PLUGIN_KEY');
    expect(filesIn(dir).filter((n) => ['b', 'c'].includes(n))).toEqual([]);
  });

  it('usage mistakes exit 2: --key without --sign, --sign with --allow-unsigned', () => {
    const key = keygen('dev.key');
    const pkg = project();
    expect(cli(['pack', pkg, '--key', key.path, '--out', 'x.golpo']).code).toBe(2);
    expect(cli(['pack', pkg, '--sign', '--allow-unsigned', '--key', key.path, '--out', 'x.golpo']).code).toBe(2);
  });

  it('never prints the key, on success or failure', () => {
    const key = keygen('dev.key');
    const body = key.pem.replace(/-----[A-Z ]+-----/g, '').replace(/\s+/g, '');
    const results = [
      cli(['pack', project(), '--unpacked', '--sign', '--key', key.path, '--out', 'ok']),
      cli(['pack', project({ name: 'bad', manifest: { capabilities: ['nonsense'] } }), '--unpacked', '--sign', '--key', key.path, '--out', 'no']),
      cli(['pack', project({ name: 'other', manifest: { keyId: `ed25519:${'A'.repeat(43)}` } }), '--unpacked', '--sign', '--key', key.path, '--out', 'no2']),
      cli(['pack', project({ name: 'env' }), '--unpacked', '--sign', '--out', 'env-out'], { GOLPO_PLUGIN_KEY: 'not a key' }),
      cli(['pack', project({ name: 'env2' }), '--unpacked', '--sign', '--out', 'env2-out'], { GOLPO_PLUGIN_KEY: key.pem }),
    ];
    for (const r of results) {
      expect(r.all).not.toContain(body);
      expect(r.all).not.toMatch(/BEGIN PRIVATE KEY-----\s*\n/);
    }
    expect(results.map((r) => r.code)).toEqual([0, 1, 1, 1, 0]);
  });

  it.skipIf(posixOnly)('keeps the refusal of a key file that others can read', () => {
    const key = keygen('dev.key');
    chmodSync(key.path, 0o644);
    const r = cli(['pack', project(), '--unpacked', '--sign', '--key', key.path, '--out', 'out']);
    const viaSign = cli(['sign', join(dir, 'plugin'), '--key', key.path]);
    // `sign` refuses a key file others can read, and so does `pack --sign`.
    expect(viaSign.code).toBe(1);
    expect(r.code).toBe(1);
  });

  it('refuses to sign when the manifest names another key, and writes nothing', () => {
    const key = keygen('dev.key');
    const other = keygen('other.key');
    const pkg = project({ manifest: { keyId: other.keyId } });
    const r = cli(['pack', pkg, '--unpacked', '--sign', '--key', key.path, '--out', 'out']);
    expect(r.code).toBe(1);
    expect(r.err).toContain('package.bad-signature');
    expect(filesIn(dir).filter((n) => n === 'out')).toEqual([]);
  });
});

describe('verify <directory>', () => {
  function signedOutput(): { key: ReturnType<typeof keygen>; out: string } {
    const key = keygen('dev.key');
    expect(cli(['pack', project({ icon: PNG }), '--unpacked', '--sign', '--key', key.path, '--out', 'out']).code).toBe(0);
    return { key, out: join(dir, 'out') };
  }

  it('an edited bundle is package.hash-mismatch, an edited icon too (naming the field)', () => {
    const { out } = signedOutput();
    const bundle = read(out, 'plugin.js');
    bundle[bundle.length - 1] = (bundle[bundle.length - 1] as number) ^ 1;
    writeFileSync(join(out, 'plugin.js'), bundle);
    const r = cli(['verify', 'out']);
    expect(r.code).toBe(1);
    expect(codesOf(r.out)).toEqual(['package.hash-mismatch']);
    expect(r.out).toContain('bundle.sha256');
    expect(cli(['verify', 'out', '--allow-unsigned']).code).toBe(1);

    writeFileSync(join(out, 'plugin.js'), BUNDLE);
    expect(cli(['verify', 'out']).code).toBe(0);
    const icon = read(out, 'icon.png');
    icon[icon.length - 1] = (icon[icon.length - 1] as number) ^ 1;
    writeFileSync(join(out, 'icon.png'), icon);
    const i = cli(['verify', 'out']);
    expect(codesOf(i.out)).toEqual(['package.hash-mismatch']);
    expect(i.out).toContain('icon.sha256');
  });

  it('a manifest with different whitespace or key order still verifies; a changed field is package.bad-signature', () => {
    const { out } = signedOutput();
    const manifest = jsonOf(join(out, 'manifest.json'));
    writeFileSync(join(out, 'manifest.json'), `${JSON.stringify(manifest, null, '\t')}\n\n`);
    expect(cli(['verify', 'out']).code).toBe(0);
    const reversed = Object.fromEntries(Object.entries(manifest).reverse());
    writeFileSync(join(out, 'manifest.json'), JSON.stringify(reversed));
    expect(cli(['verify', 'out']).code).toBe(0);
    writeFileSync(join(out, 'manifest.json'), JSON.stringify({ ...manifest, name: 'Edited' }));
    const r = cli(['verify', 'out']);
    expect(r.code).toBe(1);
    expect(codesOf(r.out)).toEqual(['package.bad-signature']);
    expect(cli(['verify', 'out', '--allow-unsigned']).code).toBe(1);
  });

  it('a signature made by another key, a truncated and a garbage signature are package.bad-signature', () => {
    const { out } = signedOutput();
    const good = read(out, 'signature');
    const other = keygen('other.key');
    expect(cli(['pack', project({ name: 'p2' }), '--unpacked', '--sign', '--key', other.path, '--out', 'out2']).code).toBe(0);
    for (const bad of [read(dir, 'out2', 'signature'), good.subarray(0, good.length - 5), Buffer.from('garbage'), Buffer.alloc(0)]) {
      writeFileSync(join(out, 'signature'), bad);
      const r = cli(['verify', 'out']);
      expect(r.code).toBe(1);
      expect(codesOf(r.out)).toEqual(['package.bad-signature']);
      expect(cli(['verify', 'out', '--allow-unsigned']).code).toBe(1);
    }
  });

  it('a removed signature file: the manifest names a key, so package.bad-signature with or without --allow-unsigned', () => {
    const { out } = signedOutput();
    rmSync(join(out, 'signature'));
    expect(codesOf(cli(['verify', 'out']).out)).toEqual(['package.bad-signature']);
    expect(codesOf(cli(['verify', 'out', '--allow-unsigned']).out)).toEqual(['package.bad-signature']);
  });

  it('an unsigned directory fails unless --allow-unsigned, which says it is unsigned', () => {
    expect(cli(['pack', project(), '--unpacked', '--out', 'out', '--allow-unsigned']).code).toBe(0);
    const strict = cli(['verify', 'out']);
    expect(strict.code).toBe(1);
    expect(strict.out).toContain('unsigned');
    expect(strict.out).toContain('golpo-plugin sign <directory>');
    const lax = cli(['verify', 'out', '--allow-unsigned']);
    expect(lax.code).toBe(0);
    expect(lax.out).toContain('accepted because of --allow-unsigned');
  });

  it('ignores other files without reading them, and says so', () => {
    const { out } = signedOutput();
    writeFileSync(join(out, 'README.md'), '# readme');
    mkdirSync(join(out, 'src'));
    const r = cli(['verify', 'out']);
    expect(r.code, r.all).toBe(0);
    expect(r.out).toContain('ignored');
    expect(r.out).toContain('README.md, src');
    expect(verifyDirectory(out)).toMatchObject({ ok: true, ignored: ['README.md', 'src'] });
  });

  it.skipIf(posixOnly)('refuses a symlinked bundle, manifest, icon and signature (package.unsafe-path)', () => {
    const { out } = signedOutput();
    for (const name of ['plugin.js', 'manifest.json', 'icon.png', 'signature']) {
      const original = read(out, name);
      const outside = join(dir, `outside-${name}`);
      writeFileSync(outside, original);
      rmSync(join(out, name));
      symlinkSync(outside, join(out, name));
      const r = cli(['verify', 'out']);
      expect(r.code, name).toBe(1);
      expect(codesOf(r.out), name).toEqual(['package.unsafe-path']);
      rmSync(join(out, name));
      writeFileSync(join(out, name), original);
    }
    expect(cli(['verify', 'out']).code).toBe(0);
  });

  it.skipIf(posixOnly)('accepts a symlink to the directory itself (verify only reads, as for an archive)', () => {
    signedOutput();
    symlinkSync(join(dir, 'out'), join(dir, 'link'));
    expect(cli(['verify', 'link']).code).toBe(0);
  });

  it('a missing manifest is package.unreadable, a missing bundle package.bundle-missing, a missing icon manifest.invalid-field', () => {
    const { out } = signedOutput();
    rmSync(join(out, 'icon.png'));
    expect(codesOf(cli(['verify', 'out']).out)).toEqual(['manifest.invalid-field']);
    rmSync(join(out, 'plugin.js'));
    expect(codesOf(cli(['verify', 'out']).out)).toEqual(['package.bundle-missing']);
    rmSync(join(out, 'manifest.json'));
    expect(codesOf(cli(['verify', 'out']).out)).toEqual(['package.unreadable']);
    mkdirSync(join(dir, 'nothing'));
    expect(codesOf(cli(['verify', 'nothing']).out)).toEqual(['package.unreadable']);
  });

  it('reports every manifest error at once, with the app codes', () => {
    const { out } = signedOutput();
    const manifest = jsonOf(join(out, 'manifest.json'));
    writeFileSync(join(out, 'manifest.json'), JSON.stringify({ ...manifest, capabilities: ['nonsense'], version: 'x' }));
    const r = cli(['verify', 'out']);
    expect(r.code).toBe(1);
    expect(codesOf(r.out).length).toBeGreaterThanOrEqual(2);
    expect(codesOf(r.out).every((c) => c.startsWith('manifest.'))).toBe(true);
  });

  it('refuses a bundle over the size limit (package.too-large)', () => {
    const { out } = signedOutput();
    const limit = getLimits().package.maxPackageBytes;
    const big = join(dir, 'big');
    mkdirSync(big);
    writeFileSync(join(big, 'manifest.json'), read(out, 'manifest.json'));
    writeFileSync(join(big, 'plugin.js'), Buffer.alloc(limit + 1, 0x20));
    expect(codesOf(cli(['verify', 'big', '--allow-unsigned']).out)[0]).toBe('package.too-large');
  });

  it('usage: the directory is one argument, and a missing path is package.unreadable', () => {
    expect(cli(['verify', 'a', 'b']).code).toBe(2);
    expect(codesOf(cli(['verify', 'missing-dir']).out)).toEqual(['package.unreadable']);
    expect(cli(['verify', '--help']).out).toContain('directory');
  });
});

describe('unpacked packages of the Dart side (packages/golpo_plugin_host/test/fixtures/unpacked)', () => {
  const index = jsonOf(join(UNPACKED, 'unpacked.json')) as {
    items: { name: string; files: string[]; expectedTrust?: string; expectedCode?: string }[];
  };
  const keyring = new Map(
    (jsonOf(join(PACKAGES, 'keys/keyring.json')) as unknown as { keys: { keyId: string; trust: string }[] }).keys.map((k) => [k.keyId, k.trust]),
  );
  // The host API check (package.api-too-new, package.api-unsupported) is the app's, not the SDK's: its
  // manifests are valid, so `verify` accepts them.
  const apiCodes = new Set(['package.api-too-new', 'package.api-unsupported']);
  let consumed = 0;

  it.each(index.items.map((item) => [item.name, item] as const))('%s', (_name, item) => {
    consumed++;
    const path = join(UNPACKED, item.name);
    expect(filesIn(path)).toEqual([...item.files].sort());
    const verdict = verifyDirectory(path);
    if (item.expectedCode !== undefined && !apiCodes.has(item.expectedCode)) {
      expect(verdict.ok).toBe(false);
      if (!verdict.ok) expect(verdict.errors[0]?.code).toBe(item.expectedCode);
      return;
    }
    expect(verdict.ok, verdict.ok ? '' : verdict.errors.map((e) => e.code).join(', ')).toBe(true);
    if (verdict.ok && item.expectedTrust !== undefined) {
      const expected = item.expectedTrust;
      if (verdict.trust.kind === 'unsigned') expect(expected).toBe('unsigned');
      else {
        const entry = keyring.get(verdict.trust.keyId);
        const name = entry === undefined ? 'publisher-signed-unknown' : entry === 'first-party' ? 'first-party' : 'publisher-signed-pinned';
        expect(name).toBe(expected);
      }
    }
  });

  it('consumed every item of the index', () => {
    expect(consumed).toBe(index.items.length);
    expect(index.items.length).toBeGreaterThan(20);
  });
});
