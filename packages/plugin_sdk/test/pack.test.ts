// `golpo-plugin pack` and `verify` (REF-109): agreement with the app's installer on every shared
// package vector and every file of the hostile and good corpora, then the commands themselves.
//
// Reference: packages/golpo_plugin_host/lib/src/install/ (archive_reader.dart, package_verifier.dart).
// The expected verdicts are read from tools/plugin-fixtures/vectors/package.json and the corpus
// indexes (corpus.json, good.json) that the Dart tests use; nothing is retyped here, and each
// loop asserts that it consumed exactly as many cases as its file lists.
import { createHash, createPrivateKey } from 'node:crypto';
import {
  chmodSync,
  cpSync,
  existsSync,
  mkdirSync,
  mkdtempSync,
  readdirSync,
  readFileSync,
  rmSync,
  statSync,
  symlinkSync,
  utimesSync,
  writeFileSync,
} from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { type Output, run, runAsync } from '../src/cli.js';
import { verifyArchiveFile } from '../src/commands/verify.js';
import { getLimits } from '../src/policy/limits.js';
import { crc32, packageEntries, readArchive, writeArchive } from '../src/package/archive.js';
import { verifyEd25519Strict } from '../src/package/ed25519-strict.js';
import { writeFileAtomic } from '../src/package/files.js';
import { verifyArchiveBytes } from '../src/package/verify.js';
import { signArchive } from '../src/sign/archive.js';
import { signingKeyFromBytes } from '../src/sign/keys.js';
import { casesOf, loadVectors, type VectorCase } from '../src/testing/vectors.js';
import { readZipEntries } from './support/zip.js';
import { buildTestZip, type EntryKind } from './support/zip-writer.js';

const posixOnly = process.platform === 'win32';
const sdkDir = join(dirname(fileURLToPath(import.meta.url)), '..');
const FIXTURES = fileURLToPath(new URL('../../golpo_plugin_host/test/fixtures/packages/', import.meta.url));
const SAMPLE = join(sdkDir, 'test/fixtures/sdk-packed');
const PKCS8_PREFIX = Buffer.from('302e020100300506032b657004220420', 'hex');

const sha256Hex = (bytes: Uint8Array | string): string => createHash('sha256').update(bytes).digest('hex');
const json = (path: string): Record<string, unknown> => JSON.parse(readFileSync(path, 'utf8')) as Record<string, unknown>;

// ---------------------------------------------------------------------------- keys

interface FixtureKey {
  readonly label: string;
  readonly seedHex: string;
  readonly keyId: string;
}
const fixtureKeys = (json(join(FIXTURES, 'keys/keys.json')) as unknown as { keys: FixtureKey[] }).keys;
const keyByLabel = (label: string): FixtureKey => {
  const key = fixtureKeys.find((k) => k.label === label);
  if (key === undefined) throw new Error(`no fixture key ${label}`);
  return key;
};
const FIRST_PARTY = keyByLabel('golpo TEST ONLY first-party key');
const UNKNOWN_PUBLISHER = keyByLabel('golpo TEST ONLY unknown publisher key');

const keyring = new Map(
  (json(join(FIXTURES, 'keys/keyring.json')) as unknown as { keys: { keyId: string; trust: string }[] }).keys.map((k) => [
    k.keyId,
    k.trust,
  ]),
);

/** The wire name of the trust the app would assign, from the SDK's verdict and the vectors' keyring. */
function trustName(verdict: { ok: true; trust: { kind: string; keyId?: string } }): string {
  if (verdict.trust.kind === 'unsigned') return 'unsigned';
  const entry = keyring.get(verdict.trust.keyId as string);
  if (entry === undefined) return 'publisher-signed-unknown';
  return entry === 'first-party' ? 'first-party' : 'publisher-signed-pinned';
}

// ---------------------------------------------------------------------------- shared vectors

/** Bytes of a content object of the vectors README; `$sha256(<entry>)` in a JSON value is that entry's hash. */
function contentBytes(content: Record<string, unknown>, sha256Of: (entry: string) => string): Buffer {
  const known = new Set(['text', 'base64', 'json', 'padTo', 'padByte']);
  expect(Object.keys(content).filter((k) => !known.has(k)), 'unknown member in a content object').toEqual([]);
  expect(['text', 'base64', 'json'].filter((k) => k in content), 'exactly one of text, base64, json').toHaveLength(1);
  const substitute = (v: unknown): unknown => {
    if (typeof v === 'string') {
      const m = /^\$sha256\((.+)\)$/.exec(v);
      return m === null ? v : sha256Of(m[1] as string);
    }
    if (Array.isArray(v)) return v.map(substitute);
    if (typeof v === 'object' && v !== null) return Object.fromEntries(Object.entries(v).map(([k, x]) => [k, substitute(x)]));
    return v;
  };
  let base: Buffer;
  if (typeof content['text'] === 'string') base = Buffer.from(content['text'], 'utf8');
  else if (typeof content['base64'] === 'string') base = Buffer.from(content['base64'], 'base64');
  else base = Buffer.from(JSON.stringify(substitute(content['json'])), 'utf8');
  const padTo = content['padTo'];
  if (typeof padTo !== 'number') return base;
  expect(padTo).toBeGreaterThanOrEqual(base.length);
  return Buffer.concat([base, Buffer.alloc(padTo - base.length, typeof content['padByte'] === 'number' ? content['padByte'] : 0x20)]);
}

interface VectorEntry {
  readonly name: string;
  readonly content: Record<string, unknown>;
  readonly method?: string;
  readonly kind?: string;
}

function archiveOfEntries(entries: readonly VectorEntry[]): Buffer {
  const byName = new Map(entries.map((e) => [e.name, e]));
  const cache = new Map<string, Buffer>();
  const bytesOf = (name: string): Buffer => {
    const cached = cache.get(name);
    if (cached !== undefined) return cached;
    const entry = byName.get(name);
    if (entry === undefined) throw new Error(`no entry ${name} to hash`);
    const bytes = contentBytes(entry.content, (other) => {
      expect(other, 'circular $sha256 reference').not.toBe(name);
      return sha256Hex(bytesOf(other));
    });
    cache.set(name, bytes);
    return bytes;
  };
  return buildTestZip(
    entries.map((e) => {
      expect(['file', 'symlink', 'directory', 'fifo']).toContain(e.kind ?? 'file');
      expect(['deflate', 'stored']).toContain(e.method ?? 'deflate');
      return {
        name: e.name,
        data: bytesOf(e.name),
        method: e.method === 'stored' ? 'stored' : 'deflate',
        kind: (e.kind ?? 'file') as EntryKind,
      };
    }),
  );
}

describe('shared package vectors (tools/plugin-fixtures/vectors/package.json)', () => {
  const vectors = loadVectors('package.json');
  const cases = casesOf(vectors, 'cases');
  const fixtureBase = vectors.header['fixtureBase'] as string;

  it('has the limits the SDK reads from policy/limits.json', () => {
    const limits = getLimits();
    expect(vectors.limits).toEqual({
      maxPackageBytes: limits.package.maxPackageBytes,
      maxManifestBytes: limits.manifest.maxManifestBytes,
      maxIconBytes: limits.icon.maxIconBytes,
      maxSignatureBytes: limits.package.maxSignatureBytes,
      maxArchiveBytes: limits.package.maxArchiveBytes,
      maxArchiveEntries: limits.package.maxArchiveEntries,
      maxEntryNameBytes: limits.package.maxEntryNameBytes,
      maxPackageFileNameLength: limits.package.maxPackageFileNameLength,
    });
  });

  const consumed = { fixture: 0, entries: 0, accepted: 0, rejected: 0 };
  it.each(cases.map((c) => [c.name, c] as const))('%s', (_name, c: VectorCase) => {
    const archive = c['archive'] as { fixture?: string; entries?: VectorEntry[] };
    let bytes: Buffer;
    if (archive.fixture !== undefined) {
      expect(fixtureBase).toBe('packages/golpo_plugin_host/test/fixtures/packages');
      bytes = readFileSync(join(FIXTURES, archive.fixture));
      consumed.fixture++;
    } else {
      bytes = archiveOfEntries(archive.entries as VectorEntry[]);
      consumed.entries++;
    }
    const expected = c['expected'] as { ok: boolean; trust?: string; code?: string };
    const verdict = verifyArchiveBytes(bytes);
    if (expected.ok) {
      expect(verdict.ok, verdict.ok ? '' : verdict.errors.map((e) => `${e.code} ${e.detail}`).join('; ')).toBe(true);
      if (verdict.ok) expect(trustName(verdict)).toBe(expected.trust);
      consumed.accepted++;
    } else {
      expect(verdict.ok).toBe(false);
      if (!verdict.ok) expect(verdict.errors[0]?.code, verdict.errors.map((e) => `${e.code} ${e.detail}`).join('; ')).toBe(expected.code);
      consumed.rejected++;
    }
  });

  it('ran every case of the file, once', () => {
    expect(consumed.fixture + consumed.entries).toBe(cases.length);
    expect(consumed.accepted + consumed.rejected).toBe(cases.length);
    expect(consumed.fixture).toBe(cases.filter((c) => 'fixture' in (c['archive'] as object)).length);
    expect(consumed.entries).toBe(cases.filter((c) => 'entries' in (c['archive'] as object)).length);
    expect(cases.length).toBeGreaterThan(200);
  });
});

// ---------------------------------------------------------------------------- the corpora

interface Index {
  readonly items: readonly { file: string; description: string; expectedCode?: string; expectedTrust?: string }[];
}

describe('the hostile corpus and the good packages the Dart tests use', () => {
  const corpus = json(join(FIXTURES, 'corpus.json')) as unknown as Index;
  const good = json(join(FIXTURES, 'good.json')) as unknown as Index;
  const onDisk = (dir: string): string[] =>
    readdirSync(join(FIXTURES, dir))
      .filter((f) => f.endsWith('.golpo'))
      .map((f) => `${dir}/${f}`)
      .sort();

  it('lists every .golpo file of corpus/ and good/ (so none is skipped)', () => {
    expect(corpus.items.map((i) => i.file).sort()).toEqual(onDisk('corpus'));
    expect(good.items.map((i) => i.file).sort()).toEqual(onDisk('good'));
  });

  let rejected = 0;
  it.each(corpus.items.map((i) => [i.file, i] as const))('rejects %s with the code the Dart test expects', (file, item) => {
    const verdict = verifyArchiveFile(join(FIXTURES, file));
    expect(verdict.ok, item.description).toBe(false);
    if (!verdict.ok) expect(verdict.errors[0]?.code, `${item.description}: ${verdict.errors.map((e) => e.detail).join('; ')}`).toBe(item.expectedCode);
    rejected++;
  });

  let accepted = 0;
  it.each(good.items.map((i) => [i.file, i] as const))('accepts %s with the trust the Dart test expects', (file, item) => {
    const verdict = verifyArchiveFile(join(FIXTURES, file));
    expect(verdict.ok, verdict.ok ? '' : verdict.errors.map((e) => `${e.code} ${e.detail}`).join('; ')).toBe(true);
    if (verdict.ok) expect(trustName(verdict)).toBe(item.expectedTrust);
    accepted++;
  });

  it('consumed every item of both indexes', () => {
    expect(rejected).toBe(corpus.items.length);
    expect(accepted).toBe(good.items.length);
  });
});

// ---------------------------------------------------------------------------- commands

let dir: string;
beforeEach(() => {
  dir = mkdtempSync(join(tmpdir(), 'golpo-pack-test-'));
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

function io(): { io: Output; text: () => { out: string; err: string } } {
  let out = '';
  let err = '';
  return { io: { out: (t) => (out += t), err: (t) => (err += t) }, text: () => ({ out, err }) };
}

function cli(args: string[], env: Record<string, string> = {}, cwd = dir): CliResult {
  const sink = io();
  const code = run(args, sink.io, { env, cwd });
  const { out, err } = sink.text();
  return { code, out, err, all: out + err };
}

async function cliAsync(args: string[], cwd = dir): Promise<CliResult> {
  const sink = io();
  const code = await runAsync(args, sink.io, { env: {}, cwd });
  const { out, err } = sink.text();
  return { code, out, err, all: out + err };
}

/** A TEST ONLY key file for a fixture key. */
function writeKey(name: string, key: FixtureKey): string {
  const pem = createPrivateKey({ key: Buffer.concat([PKCS8_PREFIX, Buffer.from(key.seedHex, 'hex')]), format: 'der', type: 'pkcs8' })
    .export({ format: 'pem', type: 'pkcs8' })
    .toString();
  const path = join(dir, name);
  writeFileSync(path, pem, { mode: 0o600 });
  chmodSync(path, 0o600);
  return path;
}

const BUNDLE = Buffer.from('"use strict";\nglobalThis.search = async () => ({ items: [], nextPage: null });\n');
/** A minimal PNG: the signature plus padding (the reader checks the magic bytes only). */
const PNG = Buffer.concat([Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]), Buffer.alloc(32, 7)]);

interface ProjectOptions {
  readonly icon?: Buffer;
  readonly bundle?: Buffer;
  readonly manifest?: Record<string, unknown>;
  readonly name?: string;
}

/** A built plugin directory (manifest naming the bundle's real hash), ready to pack. */
function project(options: ProjectOptions = {}): string {
  const pkg = join(dir, options.name ?? 'plugin');
  mkdirSync(pkg, { recursive: true });
  const bundle = options.bundle ?? BUNDLE;
  writeFileSync(join(pkg, 'plugin.js'), bundle);
  if (options.icon !== undefined) writeFileSync(join(pkg, 'icon.png'), options.icon);
  const manifest = {
    id: 'org.example.packing',
    name: 'Packing Test',
    version: '1.2.3',
    author: { name: 'Example Author' },
    description: 'A plugin to pack.',
    apiVersion: '1.0',
    capabilities: ['search'],
    permissions: { network: ['example.org'], secureStorage: false },
    bundle: { file: 'plugin.js', sha256: sha256Hex(bundle) },
    ...(options.icon === undefined ? {} : { icon: { file: 'icon.png', sha256: sha256Hex(options.icon) } }),
    ...options.manifest,
  };
  writeFileSync(join(pkg, 'manifest.json'), `${JSON.stringify(manifest, null, 2)}\n`);
  return pkg;
}

const entriesOf = (archive: string): Map<string, Buffer> => readZipEntries(readFileSync(archive));
const codesOf = (text: string): string[] => [...text.matchAll(/^ {2}([a-z]+\.[a-z-]+) /gm)].map((m) => m[1] as string);

describe('pack', () => {
  it('writes manifest, bundle, icon in the fixed order and the app accepts the result as unsigned', () => {
    const pkg = project({ icon: PNG });
    const r = cli(['pack', pkg, '--out', 'plugin.golpo']);
    expect(r.code, r.all).toBe(0);
    expect(r.out).toContain('packed ');
    expect(r.out).toContain(sha256Hex(BUNDLE));
    expect([...entriesOf(join(dir, 'plugin.golpo')).keys()]).toEqual(['manifest.json', 'plugin.js', 'icon.png']);
    const verdict = verifyArchiveFile(join(dir, 'plugin.golpo'));
    expect(verdict.ok).toBe(true);
    if (verdict.ok) expect(verdict.trust).toEqual({ kind: 'unsigned' });
  });

  it('defaults the archive to <id>-<version>.golpo in the plugin directory', () => {
    const pkg = project();
    expect(cli(['pack', pkg]).code).toBe(0);
    expect(existsSync(join(pkg, 'org.example.packing-1.2.3.golpo'))).toBe(true);
  });

  it('accepts the directory, or its manifest.json, and defaults to the current directory', () => {
    const pkg = project();
    expect(cli(['pack', join(pkg, 'manifest.json'), '--out', 'a.golpo']).code).toBe(0);
    expect(cli(['pack', '--out', 'b.golpo'], {}, pkg).code).toBe(0);
    expect(readFileSync(join(dir, 'a.golpo')).equals(readFileSync(join(pkg, 'b.golpo')))).toBe(true);
  });

  it('is deterministic: same files, same bytes, whatever the path, the time or the creation order', () => {
    const a = project({ icon: PNG, name: 'one' });
    const b = project({ icon: PNG, name: 'nested/two/plugin' });
    const old = new Date('2001-02-03T04:05:06Z');
    for (const f of ['plugin.js', 'manifest.json', 'icon.png']) utimesSync(join(b, f), old, old);
    expect(cli(['pack', a, '--out', 'a.golpo']).code).toBe(0);
    expect(cli(['pack', b, '--out', 'b.golpo']).code).toBe(0);
    expect(cli(['pack', a, '--out', 'again.golpo']).code).toBe(0);
    const bytes = readFileSync(join(dir, 'a.golpo'));
    expect(readFileSync(join(dir, 'b.golpo')).equals(bytes)).toBe(true);
    expect(readFileSync(join(dir, 'again.golpo')).equals(bytes)).toBe(true);
  });

  it('writes the documented fixed header fields', () => {
    const pkg = project({ icon: PNG });
    cli(['pack', pkg, '--out', 'p.golpo']);
    const zip = readFileSync(join(dir, 'p.golpo'));
    expect(zip.readUInt32LE(0)).toBe(0x04034b50);
    expect(zip.readUInt16LE(4)).toBe(10); // version needed
    expect(zip.readUInt16LE(6)).toBe(0); // flags
    expect(zip.readUInt16LE(8)).toBe(0); // stored
    expect(zip.readUInt16LE(10)).toBe(0); // time
    expect(zip.readUInt16LE(12)).toBe(0x0021); // 1980-01-01
    const eocd = zip.length - 22;
    expect(zip.readUInt16LE(eocd + 20)).toBe(0); // no comment
    const cd = zip.readUInt32LE(eocd + 16);
    expect(zip.readUInt16LE(cd + 4)).toBe(0x0314);
    expect(zip.readUInt32LE(cd + 38)).toBe(0x81a40000);
    expect(zip.readUInt16LE(cd + 30)).toBe(0); // no extra field
  });

  it('packs only the files the layout names: no dotfiles, key files, sources or other archives', () => {
    const pkg = project({ icon: PNG });
    writeKey('plugin/dev.key', FIRST_PARTY);
    writeFileSync(join(pkg, '.env'), 'SECRET=1\n');
    writeFileSync(join(pkg, 'notes.txt'), 'notes\n');
    writeFileSync(join(pkg, 'other.js'), 'x');
    mkdirSync(join(pkg, 'src'));
    writeFileSync(join(pkg, 'src', 'index.ts'), 'export {};\n');
    writeFileSync(join(pkg, 'old.golpo'), 'not an archive');
    expect(cli(['pack', pkg, '--out', 'p.golpo']).code).toBe(0);
    const entries = entriesOf(join(dir, 'p.golpo'));
    expect([...entries.keys()]).toEqual(['manifest.json', 'plugin.js', 'icon.png']);
    expect(readFileSync(join(dir, 'p.golpo')).includes(Buffer.from('PRIVATE KEY'))).toBe(false);
  });

  it('packs the signature that sits beside the manifest when it verifies, and the app sees it signed', () => {
    const pkg = project();
    const key = writeKey('dev.key', UNKNOWN_PUBLISHER);
    expect(cli(['sign', pkg, '--key', key]).code).toBe(0);
    const r = cli(['pack', pkg, '--out', 'p.golpo']);
    expect(r.code, r.all).toBe(0);
    expect(r.out).toContain(`signed by key id: ${UNKNOWN_PUBLISHER.keyId}`);
    expect([...entriesOf(join(dir, 'p.golpo')).keys()]).toEqual(['manifest.json', 'plugin.js', 'signature']);
    const verdict = verifyArchiveFile(join(dir, 'p.golpo'));
    expect(verdict.ok && verdict.trust).toEqual({ kind: 'signed', keyId: UNKNOWN_PUBLISHER.keyId });
  });

  describe('unsigned packages and --allow-unsigned', () => {
    it('packs an unsigned plugin with a warning, and without it when --allow-unsigned is given', () => {
      const pkg = project();
      const warned = cli(['pack', pkg, '--out', 'a.golpo']);
      expect(warned.code).toBe(0);
      expect(warned.err).toMatch(/warning: the package is unsigned/);
      const allowed = cli(['pack', pkg, '--out', 'b.golpo', '--allow-unsigned']);
      expect(allowed.code).toBe(0);
      expect(allowed.err).toBe('');
      expect(readFileSync(join(dir, 'a.golpo')).equals(readFileSync(join(dir, 'b.golpo')))).toBe(true);
    });

    it('never packs a signature that does not verify, with or without --allow-unsigned', () => {
      const pkg = project();
      const key = writeKey('dev.key', UNKNOWN_PUBLISHER);
      cli(['sign', pkg, '--key', key]);
      const edited = json(join(pkg, 'manifest.json'));
      edited['description'] = 'Edited after signing.';
      writeFileSync(join(pkg, 'manifest.json'), `${JSON.stringify(edited, null, 2)}\n`);
      for (const extra of [[], ['--allow-unsigned']]) {
        const r = cli(['pack', pkg, '--out', 'p.golpo', ...extra]);
        expect(r.code).toBe(1);
        expect(r.err).toContain('package.bad-signature');
        expect(r.err).toContain('nothing was written');
        expect(existsSync(join(dir, 'p.golpo'))).toBe(false);
      }
    });

    it('refuses a malformed signature file and a stripped signature (manifest names a key, no signature)', () => {
      const pkg = project();
      const key = writeKey('dev.key', UNKNOWN_PUBLISHER);
      cli(['sign', pkg, '--key', key]);
      const good = readFileSync(join(pkg, 'signature'));
      writeFileSync(join(pkg, 'signature'), '{"keyId":"x"}');
      expect(cli(['pack', pkg, '--out', 'a.golpo', '--allow-unsigned']).err).toContain('package.bad-signature');
      rmSync(join(pkg, 'signature'));
      const stripped = cli(['pack', pkg, '--out', 'a.golpo', '--allow-unsigned']);
      expect(stripped.code).toBe(1);
      expect(stripped.err).toContain('package.bad-signature');
      writeFileSync(join(pkg, 'signature'), good);
      expect(cli(['pack', pkg, '--out', 'a.golpo']).code).toBe(0);
    });
  });

  describe('refuses what the app would refuse', () => {
    it('a bundle that does not match bundle.sha256 (edited after build)', () => {
      const pkg = project();
      writeFileSync(join(pkg, 'plugin.js'), `${BUNDLE.toString()}// edited\n`);
      const r = cli(['pack', pkg, '--out', 'p.golpo']);
      expect(r.code).toBe(1);
      expect(r.err).toContain('package.hash-mismatch');
      expect(existsSync(join(dir, 'p.golpo'))).toBe(false);
    });

    it('an icon that does not match icon.sha256', () => {
      const pkg = project({ icon: PNG });
      writeFileSync(join(pkg, 'icon.png'), Buffer.concat([PNG, Buffer.from([1])]));
      expect(cli(['pack', pkg, '--out', 'p.golpo']).err).toContain('package.hash-mismatch');
    });

    it('an invalid manifest, listing every error in one run', () => {
      const pkg = project({ manifest: { id: 'Bad Id', capabilities: ['filesystem'] } });
      const r = cli(['pack', pkg, '--out', 'p.golpo']);
      expect(r.code).toBe(1);
      expect(codesOf(r.err)).toEqual(expect.arrayContaining(['manifest.invalid-field', 'manifest.unknown-capability']));
    });

    it('a missing hash declaration', () => {
      const pkg = project({ manifest: { bundle: { file: 'plugin.js' } } });
      expect(cli(['pack', pkg, '--out', 'p.golpo']).err).toContain('package.hash-missing');
    });

    it('a missing bundle, a missing icon and a missing manifest', () => {
      const pkg = project({ icon: PNG });
      rmSync(join(pkg, 'icon.png'));
      expect(cli(['pack', pkg, '--out', 'p.golpo']).err).toContain('manifest.invalid-field');
      rmSync(join(pkg, 'plugin.js'));
      writeFileSync(join(pkg, 'manifest.json'), readFileSync(join(pkg, 'manifest.json')));
      expect(cli(['pack', pkg, '--out', 'p.golpo']).err).toMatch(/package.bundle-missing|manifest.invalid-field/);
      rmSync(join(pkg, 'manifest.json'));
      expect(cli(['pack', pkg, '--out', 'p.golpo']).err).toContain('package.unreadable');
      expect(cli(['pack', join(dir, 'nowhere'), '--out', 'p.golpo']).err).toContain('package.unreadable');
    });

    it('bundle names the layout forbids', () => {
      const pkg = project();
      const m = json(join(pkg, 'manifest.json'));
      m['bundle'] = { file: '../plugin.js', sha256: sha256Hex(BUNDLE) };
      writeFileSync(join(pkg, 'manifest.json'), JSON.stringify(m));
      expect(cli(['pack', pkg, '--out', 'p.golpo']).err).toContain('package.bundle-path-invalid');
    });

    it('a bundle or icon that is a nested archive, a native binary or not an image', () => {
      const zipBundle = Buffer.concat([Buffer.from('PK\x03\x04', 'latin1'), Buffer.alloc(16)]);
      expect(cli(['pack', project({ bundle: zipBundle, name: 'z' }), '--out', 'p.golpo']).err).toContain('package.unexpected-entry');
      const elf = Buffer.concat([Buffer.from([0x7f, 0x45, 0x4c, 0x46]), Buffer.alloc(16)]);
      expect(cli(['pack', project({ bundle: elf, name: 'e' }), '--out', 'p.golpo']).err).toContain('package.unexpected-entry');
      expect(cli(['pack', project({ icon: Buffer.from('not an image'), name: 'i' }), '--out', 'p.golpo']).err).toContain(
        'package.unexpected-entry',
      );
    });
  });

  describe('size limits at the boundary', () => {
    const limits = getLimits();
    /** A bundle that makes the manifest and bundle total exactly `total` bytes. */
    function projectWithTotal(total: number, name: string): string {
      const probe = project({ bundle: BUNDLE, name });
      const manifestSize = statSync(join(probe, 'manifest.json')).size;
      // The manifest does not change with the bundle's length (only its hash does, same width).
      const head = '"use strict";\n//';
      const bundle = Buffer.concat([Buffer.from(head), Buffer.alloc(total - manifestSize - head.length, 0x61)]);
      return project({ bundle, name });
    }

    it('accepts a package whose files total exactly maxPackageBytes and refuses one byte more', () => {
      const ok = projectWithTotal(limits.package.maxPackageBytes, 'edge');
      const r = cli(['pack', ok, '--out', 'edge.golpo']);
      expect(r.code, r.all).toBe(0);
      expect(statSync(join(dir, 'edge.golpo')).size).toBeLessThanOrEqual(limits.package.maxArchiveBytes);
      expect(verifyArchiveFile(join(dir, 'edge.golpo')).ok).toBe(true);
      const over = projectWithTotal(limits.package.maxPackageBytes + 1, 'over');
      const bad = cli(['pack', over, '--out', 'over.golpo']);
      expect(bad.code).toBe(1);
      expect(bad.err).toContain('package.too-large');
      expect(existsSync(join(dir, 'over.golpo'))).toBe(false);
    });

    it('accepts an icon of exactly maxIconBytes and refuses one byte more', () => {
      const icon = (size: number): Buffer => Buffer.concat([PNG, Buffer.alloc(size - PNG.length, 9)]);
      expect(cli(['pack', project({ icon: icon(limits.icon.maxIconBytes), name: 'a' }), '--out', 'a.golpo']).code).toBe(0);
      const r = cli(['pack', project({ icon: icon(limits.icon.maxIconBytes + 1), name: 'b' }), '--out', 'b.golpo']);
      expect(r.code).toBe(1);
      expect(r.err).toContain('package.too-large');
    });

    it('refuses a signature file over maxSignatureBytes', () => {
      const pkg = project();
      writeFileSync(join(pkg, 'signature'), Buffer.alloc(limits.package.maxSignatureBytes + 1, 0x20));
      expect(cli(['pack', pkg, '--out', 'p.golpo']).err).toContain('package.too-large');
    });

    it('refuses a manifest over maxManifestBytes', () => {
      const pkg = project();
      writeFileSync(join(pkg, 'manifest.json'), Buffer.alloc(limits.manifest.maxManifestBytes + 1, 0x20));
      expect(cli(['pack', pkg, '--out', 'p.golpo']).err).toContain('package.too-large');
    });

    it('verify refuses an archive over maxArchiveBytes without reading it all', () => {
      const big = join(dir, 'big.golpo');
      writeFileSync(big, Buffer.alloc(limits.package.maxArchiveBytes + 1));
      const r = cli(['verify', big]);
      expect(r.code).toBe(1);
      expect(r.out).toContain('package.too-large');
    });
  });

  describe.skipIf(posixOnly)('symbolic links', () => {
    it.each(['manifest.json', 'plugin.js', 'icon.png', 'signature'])('refuses %s as a symlink', (name) => {
      const pkg = project({ icon: PNG });
      if (name === 'signature') writeFileSync(join(dir, 'real-signature'), '{}');
      const real = join(dir, name === 'signature' ? 'real-signature' : `real-${name}`);
      if (name !== 'signature') cpSync(join(pkg, name), real);
      rmSync(join(pkg, name), { force: true });
      symlinkSync(real, join(pkg, name));
      const r = cli(['pack', pkg, '--out', 'p.golpo']);
      expect(r.code).toBe(1);
      expect(r.err).toContain('package.unsafe-path');
      expect(r.err).toContain('symbolic link');
      expect(existsSync(join(dir, 'p.golpo'))).toBe(false);
    });

    it('refuses to write through a symlink or into a directory', () => {
      const pkg = project();
      writeFileSync(join(dir, 'victim.txt'), 'precious');
      symlinkSync(join(dir, 'victim.txt'), join(dir, 'link.golpo'));
      expect(cli(['pack', pkg, '--out', 'link.golpo']).code).toBe(1);
      expect(readFileSync(join(dir, 'victim.txt'), 'utf8')).toBe('precious');
      mkdirSync(join(dir, 'dir.golpo'));
      expect(cli(['pack', pkg, '--out', 'dir.golpo']).code).toBe(1);
    });
  });

  describe('atomic writes', () => {
    it('a failed pack leaves an existing archive and the directory untouched', () => {
      const pkg = project();
      writeFileSync(join(dir, 'p.golpo'), 'previous archive');
      writeFileSync(join(pkg, 'plugin.js'), 'changed without a rebuild');
      const before = readdirSync(dir).sort();
      expect(cli(['pack', pkg, '--out', 'p.golpo']).code).toBe(1);
      expect(readFileSync(join(dir, 'p.golpo'), 'utf8')).toBe('previous archive');
      expect(readdirSync(dir).sort()).toEqual(before);
    });

    it('replaces an existing archive and leaves no temporary file', () => {
      const pkg = project();
      writeFileSync(join(dir, 'p.golpo'), 'previous archive');
      expect(cli(['pack', pkg, '--out', 'p.golpo']).code).toBe(0);
      expect(verifyArchiveFile(join(dir, 'p.golpo')).ok).toBe(true);
      expect(readdirSync(dir).filter((f) => f.endsWith('.tmp'))).toEqual([]);
    });

    it('a failure to write (missing directory) writes nothing and reports package.unreadable', () => {
      const pkg = project();
      const r = cli(['pack', pkg, '--out', 'missing/dir/p.golpo']);
      expect(r.code).toBe(1);
      expect(r.err).toContain('package.unreadable');
      expect(existsSync(join(dir, 'missing'))).toBe(false);
    });

    it.skipIf(posixOnly || process.getuid?.() === 0)('a write that fails midway removes its temporary file and keeps the old target', () => {
      const target = join(dir, 'locked');
      mkdirSync(target);
      writeFileSync(join(target, 'p.golpo'), 'old');
      chmodSync(target, 0o500);
      try {
        expect(() => writeFileAtomic(join(target, 'p.golpo'), Buffer.from('new'))).toThrow();
      } finally {
        chmodSync(target, 0o700);
      }
      expect(readdirSync(target)).toEqual(['p.golpo']);
      expect(readFileSync(join(target, 'p.golpo'), 'utf8')).toBe('old');
    });

    it('the output must end in .golpo', () => {
      const pkg = project();
      expect(cli(['pack', pkg, '--out', 'p.zip']).code).toBe(1);
      expect(existsSync(join(dir, 'p.zip'))).toBe(false);
    });
  });

  it('usage errors exit 2', () => {
    expect(cli(['pack', '--bogus']).code).toBe(2);
    expect(cli(['pack', 'a', 'b']).code).toBe(2);
    expect(cli(['pack', '--out']).code).toBe(2);
    expect(cli(['pack', '--allow-unsigned=1']).code).toBe(2);
    expect(cli(['pack', '--help']).out).toContain('--allow-unsigned');
  });
});

describe('verify', () => {
  function signedArchive(name = 'signed.golpo', key = UNKNOWN_PUBLISHER, icon?: Buffer, manifest?: Record<string, unknown>): string {
    const pkg = project({ ...(icon === undefined ? {} : { icon }), ...(manifest === undefined ? {} : { manifest }), name: `src-${name}` });
    const keyFile = writeKey(`${name}.key`, key);
    expect(cli(['sign', pkg, '--key', keyFile]).code).toBe(0);
    expect(cli(['pack', pkg, '--out', name]).code).toBe(0);
    return join(dir, name);
  }
  function unsignedArchive(name = 'unsigned.golpo', icon?: Buffer): string {
    const pkg = project({ ...(icon === undefined ? {} : { icon }), name: `src-${name}` });
    expect(cli(['pack', pkg, '--out', name]).code).toBe(0);
    return join(dir, name);
  }
  /** The files of `archive`, changed by `edit`, written back with the SDK's writer (CRCs and headers valid). */
  function rewrite(archive: string, edit: (files: Map<string, Buffer>) => void, out = archive): string {
    const files = entriesOf(archive);
    edit(files);
    writeFileSync(out, writeArchive([...files.entries()].map(([name, data]) => ({ name, data }))));
    return out;
  }

  it('accepts a signed package, naming the key id and the bundle hash, and exits 0', () => {
    const archive = signedArchive('s.golpo', FIRST_PARTY, PNG);
    const r = cli(['verify', archive]);
    expect(r.code, r.all).toBe(0);
    expect(r.out).toContain('valid (org.example.packing 1.2.3)');
    expect(r.out).toContain(`signed by key id: ${FIRST_PARTY.keyId}`);
    expect(r.out).toContain(sha256Hex(BUNDLE));
    expect(r.out).toContain(sha256Hex(PNG));
  });

  it('reports an unsigned package and fails, unless --allow-unsigned', () => {
    const archive = unsignedArchive();
    const refused = cli(['verify', archive]);
    expect(refused.code).toBe(1);
    expect(refused.out).toMatch(/unsigned/);
    expect(refused.out).toContain('--allow-unsigned');
    const allowed = cli(['verify', archive, '--allow-unsigned']);
    expect(allowed.code, allowed.all).toBe(0);
    expect(allowed.out).toMatch(/unsigned/);
    expect(cli(['verify', '--allow-unsigned', archive]).code).toBe(0);
  });

  it('--allow-unsigned never excuses a bad signature or any other failure', () => {
    const archive = signedArchive();
    const tampered = rewrite(archive, (files) => files.set('signature', Buffer.from(`{"keyId":"${UNKNOWN_PUBLISHER.keyId}","alg":"ed25519","sig":"${'A'.repeat(86)}"}`)), join(dir, 't.golpo'));
    const r = cli(['verify', tampered, '--allow-unsigned']);
    expect(r.code).toBe(1);
    expect(codesOf(r.out)).toEqual(['package.bad-signature']);
    const stripped = rewrite(archive, (files) => files.delete('signature'), join(dir, 'stripped.golpo'));
    expect(codesOf(cli(['verify', stripped, '--allow-unsigned']).out)).toEqual(['package.bad-signature']);
    expect(cli(['verify', join(dir, 'missing.golpo'), '--allow-unsigned']).out).toContain('package.unreadable');
  });

  it('a changed byte of the bundle is package.hash-mismatch', () => {
    const archive = signedArchive();
    const tampered = rewrite(archive, (files) => {
      const bundle = Buffer.from(files.get('plugin.js') as Buffer);
      bundle[bundle.length - 1] = (bundle[bundle.length - 1] as number) ^ 1;
      files.set('plugin.js', bundle);
    }, join(dir, 't.golpo'));
    const r = cli(['verify', tampered]);
    expect(r.code).toBe(1);
    expect(codesOf(r.out)).toEqual(['package.hash-mismatch']);
  });

  it('a raw flipped byte inside a stored entry is package.unreadable (CRC-32)', () => {
    const archive = signedArchive();
    const bytes = readFileSync(archive);
    const at = bytes.indexOf(BUNDLE);
    bytes[at + 3] = (bytes[at + 3] as number) ^ 1;
    writeFileSync(join(dir, 't.golpo'), bytes);
    expect(codesOf(cli(['verify', join(dir, 't.golpo')]).out)).toEqual(['package.unreadable']);
  });

  it('a changed manifest, or a signature of another manifest, is package.bad-signature', () => {
    const archive = signedArchive('a.golpo');
    const edited = rewrite(archive, (files) => {
      const m = JSON.parse((files.get('manifest.json') as Buffer).toString('utf8')) as Record<string, unknown>;
      m['description'] = 'Changed after signing.';
      files.set('manifest.json', Buffer.from(JSON.stringify(m, null, 2)));
    }, join(dir, 'edited.golpo'));
    expect(codesOf(cli(['verify', edited]).out)).toEqual(['package.bad-signature']);
    const other = signedArchive('b.golpo', UNKNOWN_PUBLISHER, undefined, { description: 'Another plugin.' });
    const swapped = rewrite(archive, (files) => files.set('signature', entriesOf(other).get('signature') as Buffer), join(dir, 'swapped.golpo'));
    expect(codesOf(cli(['verify', swapped]).out)).toEqual(['package.bad-signature']);
  });

  it('a signature made by another key than the manifest names is package.bad-signature', () => {
    const archive = signedArchive('a.golpo', UNKNOWN_PUBLISHER);
    const sigOfFirstParty = entriesOf(signedArchive('b.golpo', FIRST_PARTY)).get('signature') as Buffer;
    const swapped = rewrite(archive, (files) => files.set('signature', sigOfFirstParty), join(dir, 'swapped.golpo'));
    expect(cli(['verify', swapped]).out).toContain('different keys');
  });

  it('reports every manifest error at once, with the app codes', () => {
    const archive = unsignedArchive();
    const bad = rewrite(archive, (files) => {
      const m = JSON.parse((files.get('manifest.json') as Buffer).toString('utf8')) as Record<string, unknown>;
      m['id'] = 'Bad Id';
      m['capabilities'] = ['filesystem'];
      files.set('manifest.json', Buffer.from(JSON.stringify(m)));
    }, join(dir, 'bad.golpo'));
    const r = cli(['verify', bad]);
    expect(r.code).toBe(1);
    expect(codesOf(r.out)).toEqual(expect.arrayContaining(['manifest.invalid-field', 'manifest.unknown-capability']));
    expect(r.out).toMatch(/\d problems/);
  });

  it('refuses an extra entry, a traversal name and a symlink entry with the app codes', () => {
    const archive = unsignedArchive();
    const base = [...entriesOf(archive).entries()].map(([name, data]) => ({ name, data }));
    const verdictOf = (extra: { name: string; kind?: EntryKind }): string[] => {
      const file = join(dir, 'h.golpo');
      writeFileSync(file, buildTestZip([...base, { name: extra.name, data: Buffer.from('x'), ...(extra.kind === undefined ? {} : { kind: extra.kind }) }]));
      return codesOf(cli(['verify', file]).out);
    };
    expect(verdictOf({ name: 'lib/native.so' })).toEqual(['package.unexpected-entry']);
    expect(verdictOf({ name: '../../manifest.json' })).toEqual(['package.unsafe-path']);
    expect(verdictOf({ name: 'plugin.js', kind: 'symlink' })).toEqual(['package.unsafe-path']);
  });

  it('a decompression bomb is stopped at the declared size (package.too-large) without being inflated', () => {
    const archive = unsignedArchive();
    const files = entriesOf(archive);
    // Headers claim 100 bytes; the deflate stream inflates to 64 MB of spaces.
    const bomb = buildTestZip([
      { name: 'manifest.json', data: files.get('manifest.json') as Buffer },
      { name: 'plugin.js', data: Buffer.alloc(64 * 1024 * 1024, 0x20), method: 'deflate' },
    ]);
    const file = join(dir, 'bomb.golpo');
    writeFileSync(file, bomb);
    expect(bomb.length).toBeLessThan(getLimits().package.maxArchiveBytes);
    expect(codesOf(cli(['verify', file]).out)).toEqual(['package.too-large']);
  });

  it('treats garbage, a truncated archive and an empty file as package.unreadable', () => {
    const good = readFileSync(unsignedArchive());
    for (const [name, bytes] of [
      ['garbage', Buffer.from('this is not a zip file at all, just text')],
      ['truncated', good.subarray(0, good.length - 10)],
      ['empty', Buffer.alloc(0)],
      ['trailing', Buffer.concat([good, Buffer.from('x')])],
    ] as const) {
      writeFileSync(join(dir, `${name}.golpo`), bytes);
      expect(codesOf(cli(['verify', join(dir, `${name}.golpo`)]).out), name).toEqual(['package.unreadable']);
    }
  });

  it('usage: one path, known options; a directory is an unpacked package (pack-unpacked.test.ts)', () => {
    expect(cli(['verify']).code).toBe(2);
    expect(cli(['verify', 'a', 'b']).code).toBe(2);
    expect(cli(['verify', '--nope', 'a']).code).toBe(2);
    const pkg = project();
    const r = cli(['verify', pkg]);
    expect(r.code).toBe(1);
    expect(r.out).toContain('unsigned');
    expect(cli(['verify', '--help']).out).toContain('--allow-unsigned');
  });

  it('accepts a symlink to a package file (verify only reads)', () => {
    const archive = unsignedArchive();
    if (posixOnly) return;
    symlinkSync(archive, join(dir, 'link.golpo'));
    expect(cli(['verify', 'link.golpo', '--allow-unsigned']).code).toBe(0);
  });

  it('strict Ed25519: a small-order key and a non-canonical scalar never verify', () => {
    const identity = Buffer.alloc(32);
    identity[0] = 1;
    expect(verifyEd25519Strict(Buffer.from('m'), Buffer.concat([identity, Buffer.alloc(32)]), identity)).toBe(false);
    const key = signingKeyFromBytes(Buffer.from(UNKNOWN_PUBLISHER.seedHex));
    const signature = key.sign(Buffer.from('m'));
    expect(verifyEd25519Strict(Buffer.from('m'), signature, Buffer.from(key.keyId.slice(8), 'base64url'))).toBe(true);
    expect(verifyEd25519Strict(Buffer.from('n'), signature, Buffer.from(key.keyId.slice(8), 'base64url'))).toBe(false);
  });
});

describe('sign on an archive', () => {
  it('signing the archive and packing a signed directory give the same bytes', () => {
    const pkg = project({ icon: PNG });
    const key = writeKey('dev.key', UNKNOWN_PUBLISHER);
    expect(cli(['pack', pkg, '--out', 'unsigned.golpo']).code).toBe(0);
    const signed = cli(['sign', 'unsigned.golpo', '--key', key]);
    expect(signed.code, signed.all).toBe(0);
    expect(signed.out).toContain(`key id: ${UNKNOWN_PUBLISHER.keyId}`);
    expect(signed.out).toContain('added keyId');
    expect(cli(['sign', pkg, '--key', key]).code).toBe(0);
    expect(cli(['pack', pkg, '--out', 'from-dir.golpo']).code).toBe(0);
    expect(readFileSync(join(dir, 'unsigned.golpo')).equals(readFileSync(join(dir, 'from-dir.golpo')))).toBe(true);
    expect(readdirSync(dir).filter((f) => f.endsWith('.tmp'))).toEqual([]);
  });

  it('keeps the bundle and icon byte for byte and only adds keyId and signature', () => {
    const pkg = project({ icon: PNG });
    const key = writeKey('dev.key', UNKNOWN_PUBLISHER);
    cli(['pack', pkg, '--out', 'p.golpo']);
    const before = entriesOf(join(dir, 'p.golpo'));
    cli(['sign', 'p.golpo', '--key', key]);
    const after = entriesOf(join(dir, 'p.golpo'));
    expect([...after.keys()]).toEqual(['manifest.json', 'plugin.js', 'icon.png', 'signature']);
    expect(after.get('plugin.js')?.equals(before.get('plugin.js') as Buffer)).toBe(true);
    expect(after.get('icon.png')?.equals(before.get('icon.png') as Buffer)).toBe(true);
    const manifest = JSON.parse((after.get('manifest.json') as Buffer).toString('utf8')) as Record<string, unknown>;
    expect(manifest['keyId']).toBe(UNKNOWN_PUBLISHER.keyId);
    expect(Object.keys(manifest).slice(0, -1)).toEqual(Object.keys(JSON.parse((before.get('manifest.json') as Buffer).toString('utf8'))));
  });

  it('signs again with the same key, replacing the signature; another key is refused', () => {
    const pkg = project();
    const key = writeKey('dev.key', UNKNOWN_PUBLISHER);
    cli(['pack', pkg, '--out', 'p.golpo']);
    cli(['sign', 'p.golpo', '--key', key]);
    const first = readFileSync(join(dir, 'p.golpo'));
    const again = cli(['sign', 'p.golpo', '--key', key]);
    expect(again.code, again.all).toBe(0);
    expect(again.out).toContain('replaced its signature');
    expect(readFileSync(join(dir, 'p.golpo')).equals(first)).toBe(true);
    const other = writeKey('other.key', FIRST_PARTY);
    const refused = cli(['sign', 'p.golpo', '--key', other]);
    expect(refused.code).toBe(1);
    expect(refused.err).toContain('package.bad-signature');
    expect(readFileSync(join(dir, 'p.golpo')).equals(first)).toBe(true);
  });

  it('does not sign an archive the app would reject, and leaves it untouched', () => {
    const pkg = project();
    const key = writeKey('dev.key', UNKNOWN_PUBLISHER);
    cli(['pack', pkg, '--out', 'p.golpo']);
    const files = entriesOf(join(dir, 'p.golpo'));
    files.set('plugin.js', Buffer.from('tampered'));
    writeFileSync(join(dir, 'bad.golpo'), writeArchive([...files.entries()].map(([name, data]) => ({ name, data }))));
    const before = readFileSync(join(dir, 'bad.golpo'));
    const r = cli(['sign', 'bad.golpo', '--key', key]);
    expect(r.code).toBe(1);
    expect(r.err).toContain('package.hash-mismatch');
    expect(readFileSync(join(dir, 'bad.golpo')).equals(before)).toBe(true);
    writeFileSync(join(dir, 'junk.golpo'), 'junk');
    expect(cli(['sign', 'junk.golpo', '--key', key]).err).toContain('package.unreadable');
    expect(cli(['sign', 'nowhere.golpo', '--key', key]).err).toContain('package.unreadable');
  });

  it('signArchive is exported for programmatic use', () => {
    const pkg = project();
    cli(['pack', pkg, '--out', 'p.golpo']);
    const key = signingKeyFromBytes(Buffer.from(UNKNOWN_PUBLISHER.seedHex));
    const result = signArchive({ target: join(dir, 'p.golpo'), key });
    expect(result.keyId).toBe(UNKNOWN_PUBLISHER.keyId);
    expect(result.addedKeyId).toBe(true);
  });
});

describe('round trip: build, pack, sign, verify', () => {
  it('works end to end through the CLI, and the verified package carries the built bundle', async () => {
    const pkg = join(dir, 'proj');
    mkdirSync(join(pkg, 'src'), { recursive: true });
    writeFileSync(join(pkg, 'src/index.js'), "export default { async search(q) { return { items: [{ id: 'a', title: q }], nextPage: null }; } };\n");
    writeFileSync(
      join(pkg, 'manifest.json'),
      JSON.stringify({
        id: 'org.example.roundtrip',
        name: 'Round Trip',
        version: '0.1.0',
        author: { name: 'Example Author' },
        description: 'Round trip.',
        apiVersion: '1.0',
        capabilities: ['search'],
        permissions: { network: ['example.org'], secureStorage: false },
        bundle: { file: 'plugin.js', sha256: '' },
      }),
    );
    expect((await cliAsync(['build'], pkg)).code).toBe(0);
    const keyFile = join(dir, 'dev.key');
    expect(cli(['keygen', '--out', keyFile]).code).toBe(0);
    const packed = cli(['pack', '--out', 'plugin.golpo'], {}, pkg);
    expect(packed.code, packed.all).toBe(0);
    expect(cli(['sign', 'plugin.golpo', '--key', keyFile], {}, pkg).code).toBe(0);
    const verified = cli(['verify', 'plugin.golpo'], {}, pkg);
    expect(verified.code, verified.all).toBe(0);
    const manifest = json(join(pkg, 'manifest.json')) as { bundle: { sha256: string } };
    expect(verified.out).toMatch(/key id: ed25519:/);
    expect(verified.out).toContain(manifest.bundle.sha256);
    const entries = entriesOf(join(pkg, 'plugin.golpo'));
    expect(sha256Hex(entries.get('plugin.js') as Buffer)).toBe(manifest.bundle.sha256);
  });
});

describe('the committed sdk-packed sample', () => {
  // packages/golpo_plugin_host/test/install/sdk_packed_sample_test.dart runs the app's installer on
  // these archives. Regenerate with `npm run fixtures:sdk-packed`; this test fails when they are stale.
  it('is current: packing and signing its sources gives its committed archives', () => {
    const work = join(dir, 'sample');
    cpSync(join(SAMPLE, 'src'), work, { recursive: true });
    const unsigned = cli(['pack', work, '--out', 'unsigned.golpo', '--allow-unsigned']);
    expect(unsigned.code, unsigned.all).toBe(0);
    const keyFile = writeKey('first-party.key', FIRST_PARTY);
    expect(cli(['sign', work, '--key', keyFile]).code).toBe(0);
    const signed = cli(['pack', work, '--out', 'signed.golpo']);
    expect(signed.code, signed.all).toBe(0);
    const names = ['signed.golpo', 'unsigned.golpo'];
    if (process.env['GOLPO_WRITE_SDK_PACKED'] === '1') {
      for (const f of names) cpSync(join(dir, f), join(SAMPLE, f));
    }
    for (const f of names) {
      expect(readFileSync(join(SAMPLE, f)).equals(readFileSync(join(dir, f))), `${f} is stale: run npm run fixtures:sdk-packed`).toBe(true);
    }
    expect(readdirSync(SAMPLE).sort()).toEqual(['README.md', 'signed.golpo', 'src', 'unsigned.golpo']);
    expect(readdirSync(join(SAMPLE, 'src')).sort()).toEqual(['icon.png', 'manifest.json', 'plugin.js']);
  });

  it('the committed archives verify with the app trust the Dart test expects', () => {
    const signed = verifyArchiveFile(join(SAMPLE, 'signed.golpo'));
    expect(signed.ok && trustName(signed)).toBe('first-party');
    const unsigned = verifyArchiveFile(join(SAMPLE, 'unsigned.golpo'));
    expect(unsigned.ok && trustName(unsigned)).toBe('unsigned');
  });
});

describe('the reader and the writer agree', () => {
  it('readArchive returns exactly the files that writeArchive was given', () => {
    const src = join(SAMPLE, 'src');
    const files = {
      manifest: readFileSync(join(src, 'manifest.json')),
      bundleName: 'plugin.js',
      bundle: readFileSync(join(src, 'plugin.js')),
      iconName: 'icon.png',
      icon: readFileSync(join(src, 'icon.png')),
      signature: Buffer.from('{}'),
    };
    const read = readArchive(writeArchive(packageEntries(files)));
    expect(read.ok).toBe(true);
    if (!read.ok) return;
    expect(read.files.bundleName).toBe('plugin.js');
    expect(read.files.iconName).toBe('icon.png');
    for (const key of ['manifest', 'bundle', 'icon', 'signature'] as const) {
      expect(Buffer.from(read.files[key] as Uint8Array).equals(files[key]), key).toBe(true);
    }
  });

  it('crc32 is the standard CRC-32', () => {
    expect(crc32(Buffer.from('123456789'))).toBe(0xcbf43926);
  });
});
