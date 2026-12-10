// REF-108: RFC 8785 canonical JSON, keygen and sign, and agreement with the app.
//
// * JCS: RFC 8785 number table (appendix B) from IEEE-754 bit patterns, the
//   shared vectors tools/plugin-fixtures/vectors/canonical.json (hand-written
//   cases checked against the host when generated, plus the host's canonical
//   SHA-256 of every manifest.json case), and direct value cases.
// * Key hygiene: owner-only key files, exclusive creation, env-secret input, no
//   key on the command line, no key material in any output of any failure.
// * Agreement with the app, both ways: re-signing every committed fixture
//   package (made by the Dart generator with TEST ONLY keys) gives byte-identical
//   `signature` files; and test/fixtures/sdk-signed/ (made here by the SDK) is
//   verified by the app's installer in
//   packages/golpo_plugin_host/test/install/sdk_signed_sample_test.dart.
//
// Everything is written below a fresh temporary directory that is removed after
// each test. The only keys are the TEST ONLY fixture keys (public seeds in
// packages/golpo_plugin_host/test/fixtures/packages/keys/keys.json) and keys
// derived here from labels that say TEST ONLY.
import { createHash, createPrivateKey, generateKeyPairSync } from 'node:crypto';
import {
  chmodSync,
  copyFileSync,
  existsSync,
  lstatSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  readdirSync,
  rmSync,
  statSync,
  symlinkSync,
  writeFileSync,
} from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { run } from '../src/cli.js';
import { getLimits } from '../src/policy/limits.js';
import {
  CanonicalJsonError,
  canonicalJson,
  canonicalJsonString,
  compareUtf16,
  formatJcsNumber,
  KEY_ENV,
  KeyError,
  keyIdOf,
  parseStrictJson,
  readKeyFile,
  signatureFileBytes,
  signingKeyFromBytes,
  signManifest,
  StrictJsonError,
  type JsonObject,
} from '../src/index.js';
import { casesOf, loadVectors, type VectorCase } from '../src/testing/vectors.js';
import { readZipEntries } from './support/zip.js';

const posixOnly = process.platform === 'win32';
const FIXTURES = fileURLToPath(new URL('../../golpo_plugin_host/test/fixtures/packages/', import.meta.url));
const SAMPLE_DIR = fileURLToPath(new URL('./fixtures/sdk-signed/', import.meta.url));
const PKCS8_PREFIX = Buffer.from('302e020100300506032b657004220420', 'hex');

/** The JSON text of a six-character escape (kept out of the source as a literal). */
const esc = (hex: string): string => `\\u${hex}`;

interface FixtureKey {
  readonly label: string;
  readonly seedHex: string;
  readonly keyId: string;
}
const fixtureKeys = (
  JSON.parse(readFileSync(join(FIXTURES, 'keys/keys.json'), 'utf8')) as { keys: FixtureKey[] }
).keys;
const fixtureKey = (label: string): FixtureKey => {
  const key = fixtureKeys.find((k) => k.label === label);
  if (key === undefined) throw new Error(`no fixture key ${label}`);
  return key;
};

/** A TEST ONLY seed derived from a label. */
const testSeed = (label: string): Buffer => createHash('sha256').update(`golpo TEST ONLY ${label}`).digest();
const pemOf = (seed: Buffer): string =>
  createPrivateKey({ key: Buffer.concat([PKCS8_PREFIX, seed]), format: 'der', type: 'pkcs8' })
    .export({ format: 'pem', type: 'pkcs8' })
    .toString();

/** Every spelling of the key material we check outputs for. */
function materialOf(seed: Buffer): string[] {
  const der = Buffer.concat([PKCS8_PREFIX, seed]);
  return [seed, der].flatMap((b) => [
    b.toString('hex'),
    b.toString('hex').toUpperCase(),
    b.toString('base64'),
    b.toString('base64url'),
  ]);
}

/** Fails when any 16-character window of any material spelling occurs in `text`. */
function expectNoMaterial(text: string, material: readonly string[]): void {
  for (const form of material) {
    for (let i = 0; i + 16 <= form.length; i++) {
      const window = form.slice(i, i + 16);
      if (text.includes(window)) throw new Error(`key material found in output: ${JSON.stringify(text)}`);
    }
  }
}

let dir: string;
beforeEach(() => {
  dir = mkdtempSync(join(tmpdir(), 'golpo-sign-test-'));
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
  const code = run(args, { out: (t) => (out += t), err: (t) => (err += t) }, { env, cwd });
  return { code, out, err, all: out + err };
}

function writeKey(name: string, content: string | Buffer, mode = 0o600): string {
  const path = join(dir, name);
  writeFileSync(path, content, { mode });
  chmodSync(path, mode);
  return path;
}

const sha256Hex = (bytes: Uint8Array): string => createHash('sha256').update(bytes).digest('hex');

/** An unpacked package in `dir` (or `sub`), valid for signing; returns its directory. */
function writePackage(manifest: Record<string, unknown> = {}, sub = 'pkg'): string {
  const pkg = join(dir, sub);
  mkdirSync(pkg, { recursive: true });
  const bundle = Buffer.from('export default {};\n');
  writeFileSync(join(pkg, 'plugin.js'), bundle);
  const m = {
    id: 'org.example.signing',
    name: 'Signing Test',
    version: '1.0.0',
    author: { name: 'Example Author' },
    description: 'A plugin to sign.',
    apiVersion: '1.0',
    capabilities: ['search'],
    permissions: { network: ['example.org'], secureStorage: false },
    bundle: { file: 'plugin.js', sha256: sha256Hex(bundle) },
    ...manifest,
  };
  writeFileSync(join(pkg, 'manifest.json'), `${JSON.stringify(m, null, 2)}\n`);
  return pkg;
}

/** Bytes of a content object of the vectors README. */
function contentBytes(content: Record<string, unknown>): Buffer {
  let base: Buffer;
  if (typeof content['text'] === 'string') base = Buffer.from(content['text'], 'utf8');
  else if (typeof content['base64'] === 'string') base = Buffer.from(content['base64'], 'base64');
  else base = Buffer.from(JSON.stringify(content['json']), 'utf8');
  const padTo = content['padTo'];
  if (typeof padTo !== 'number') return base;
  const pad = typeof content['padByte'] === 'number' ? content['padByte'] : 0x20;
  return Buffer.concat([base, Buffer.alloc(padTo - base.length, pad)]);
}

type Verdict = { ok: true; canonical: string; sha256: string } | { ok: false; code: string; field?: string };
function sdkVerdict(bytes: Uint8Array): Verdict {
  try {
    const canonical = canonicalJson(parseStrictJson(bytes));
    return { ok: true, canonical: new TextDecoder().decode(canonical), sha256: sha256Hex(canonical) };
  } catch (error) {
    if (!(error instanceof StrictJsonError)) throw error;
    return error.field === undefined ? { ok: false, code: error.code } : { ok: false, code: error.code, field: error.field };
  }
}

// ---------------------------------------------------------------------------- JCS

describe('RFC 8785 number serialisation', () => {
  // RFC 8785 appendix B: IEEE-754 bit pattern -> canonical text.
  const appendixB: [string, string][] = [
    ['0000000000000000', '0'],
    ['8000000000000000', '0'],
    ['0000000000000001', '5e-324'],
    ['8000000000000001', '-5e-324'],
    ['7fefffffffffffff', '1.7976931348623157e+308'],
    ['ffefffffffffffff', '-1.7976931348623157e+308'],
    ['4340000000000000', '9007199254740992'],
    ['c340000000000000', '-9007199254740992'],
    ['4430000000000000', '295147905179352830000'],
    ['44b52d02c7e14af5', '9.999999999999997e+22'],
    ['44b52d02c7e14af6', '1e+23'],
    ['44b52d02c7e14af7', '1.0000000000000001e+23'],
    ['444b1ae4d6e2ef4e', '999999999999999700000'],
    ['444b1ae4d6e2ef4f', '999999999999999900000'],
    ['444b1ae4d6e2ef50', '1e+21'],
    ['3eb0c6f7a0b5ed8c', '9.999999999999997e-7'],
    ['3eb0c6f7a0b5ed8d', '0.000001'],
    ['41b3de4355555553', '333333333.3333332'],
    ['41b3de4355555554', '333333333.33333325'],
    ['41b3de4355555555', '333333333.3333333'],
    ['41b3de4355555556', '333333333.3333334'],
    ['41b3de4355555557', '333333333.33333343'],
    ['becbf647612f3696', '-0.0000033333333333333333'],
    ['43143ff3c1cb0959', '1424953923781206.2'],
  ];
  const fromBits = (hex: string): number => Buffer.from(hex, 'hex').readDoubleBE(0);

  it.each(appendixB)('%s serialises as %s', (bits, expected) => {
    expect(formatJcsNumber(fromBits(bits))).toBe(expected);
    expect(canonicalJsonString([fromBits(bits)])).toBe(`[${expected}]`);
  });

  it('rejects NaN and the infinities (7fffffffffffffff, 7ff0000000000000)', () => {
    for (const bits of ['7fffffffffffffff', '7ff0000000000000', 'fff0000000000000']) {
      expect(() => formatJcsNumber(fromBits(bits))).toThrow(CanonicalJsonError);
      expect(() => canonicalJson({ n: fromBits(bits) })).toThrow(/n has no JSON form/);
    }
  });

  it('switches to exponent form exactly at 1e21 and 1e-7', () => {
    expect(formatJcsNumber(1e20)).toBe('100000000000000000000');
    expect(formatJcsNumber(1e21)).toBe('1e+21');
    expect(formatJcsNumber(1e-6)).toBe('0.000001');
    expect(formatJcsNumber(1e-7)).toBe('1e-7');
    expect(formatJcsNumber(-0)).toBe('0');
  });
});

describe('RFC 8785 values', () => {
  it('sorts members by UTF-16 code units (astral before U+E000), not code points or locale', () => {
    const grin = '\u{1F600}';
    const value = { '\u{fb33}': 1, [grin]: 2, '\u{e000}': 3, a: 4, B: 5, '': 6, '10': 7, '9': 8 };
    expect(canonicalJsonString(value)).toBe(`{"":6,"10":7,"9":8,"B":5,"a":4,"${grin}":2,"\u{e000}":3,"\u{fb33}":1}`);
    expect(compareUtf16(grin, '\u{e000}')).toBeLessThan(0);
    expect(compareUtf16('a', 'ab')).toBeLessThan(0);
  });

  it('escapes only what RFC 8785 requires, with lowercase hex', () => {
    const s = '\u{0}\u{1f}\u{7f}\b\t\n\f\r"\\/\u{2028}\u{e9}';
    expect(canonicalJsonString(s)).toBe(`"${esc('0000')}${esc('001f')}\u{7f}\\b\\t\\n\\f\\r\\"\\\\/\u{2028}\u{e9}"`);
  });

  it('treats __proto__ as an ordinary member', () => {
    const value = JSON.parse('{"__proto__":{"x":1},"a":2}') as object;
    expect(canonicalJsonString(value)).toBe('{"__proto__":{"x":1},"a":2}');
  });

  it('rejects values JCS cannot represent instead of changing them', () => {
    const cyclic: Record<string, unknown> = {};
    cyclic['self'] = cyclic;
    const bad: [unknown, RegExp][] = [
      [{ a: undefined }, /a has no JSON form/],
      [[1, undefined], /\[1\] has no JSON form/],
      [{ n: 1n }, /bigint/],
      [{ f: () => 1 }, /function/],
      [new Map(), /not a plain object/],
      [new Date(0), /not a plain object/],
      [cyclic, /contains itself/],
      [new Array<number>(2), /hole/],
      [{ [Symbol('s')]: 1 }, /symbol key/],
      ['a\u{d800}', /lone surrogate/],
      [{ ['\u{dc00}']: 1 }, /lone surrogate/],
    ];
    for (const [value, message] of bad) expect(() => canonicalJson(value)).toThrow(message);
  });

  it('outputs UTF-8 (4 bytes for an astral character)', () => {
    expect(Buffer.from(canonicalJson(['\u{1F600}'])).toString('hex')).toBe('5b22f09f988022' + '5d');
  });
});

describe('shared vectors: canonical.json', () => {
  const vectors = loadVectors('canonical.json');

  it('assumes the limits the SDK uses', () => {
    const manifest = getLimits().manifest;
    expect(vectors.limits).toEqual({
      maxManifestBytes: manifest.maxManifestBytes,
      maxManifestDepth: manifest.maxManifestDepth,
      maxSafeInteger: manifest.maxSafeInteger,
    });
  });

  it.each(casesOf(vectors, 'cases').map((c) => [c.name, c] as const))('%s', (_, c: VectorCase) => {
    expect(Object.keys(c).sort()).toEqual(['description', 'expected', 'input', 'name']);
    const expected = c['expected'] as Verdict;
    expect(sdkVerdict(contentBytes(c['input'] as Record<string, unknown>))).toEqual(expected);
    if (expected.ok) expect(sha256Hex(Buffer.from(expected.canonical, 'utf8'))).toBe(expected.sha256);
  });

  it('has the RFC 8785 examples and the adversarial cases', () => {
    const names = casesOf(vectors, 'cases').map((c) => c.name);
    for (const name of [
      'rfc8785-3.2.2-example',
      'rfc8785-3.2.3-sorting',
      'rfc8785-3.2.4-no-normalisation',
      'number-appendix-b-1e21',
      'order-astral-vs-private-use',
      'duplicate-key-escaped',
      'depth-32-objects',
      'depth-33-objects',
      'string-lone-high-surrogate',
    ]) {
      expect(names).toContain(name);
    }
  });

  // Every manifest.json case: the SDK reads the same bytes to the same verdict and, when they
  // read, to byte-identical canonical bytes (compared by the host's SHA-256).
  const manifestVectors = loadVectors('manifest.json');
  const inputs = new Map(casesOf(manifestVectors, 'cases').map((c) => [c.name, c]));

  it('covers every manifest.json case', () => {
    expect(casesOf(vectors, 'manifestCases').map((c) => c.name)).toEqual([...inputs.keys()]);
  });

  it.each(casesOf(vectors, 'manifestCases').map((c) => [c.name, c] as const))('manifest case %s', (name, c) => {
    const input = inputs.get(name);
    expect(input).toBeDefined();
    const bytes =
      input?.['inputEncoding'] === 'bytes'
        ? contentBytes(input['input'] as Record<string, unknown>)
        : Buffer.from(JSON.stringify(input?.['input']), 'utf8');
    const verdict = sdkVerdict(bytes);
    const expected = c['expected'] as { ok: boolean; sha256?: string; code?: string; field?: string };
    if (verdict.ok) expect({ ok: true, sha256: verdict.sha256 }).toEqual(expected);
    else expect(verdict).toEqual(expected);
  });
});

describe('strict reading', () => {
  const read = (text: string): unknown => parseStrictJson(Buffer.from(text, 'utf8'));
  const codeOf = (text: string | Buffer): string | undefined => {
    try {
      parseStrictJson(typeof text === 'string' ? Buffer.from(text, 'utf8') : text);
      return undefined;
    } catch (error) {
      return error instanceof StrictJsonError ? `${error.code}${error.field === undefined ? '' : ` ${error.field}`}` : 'other';
    }
  };

  it('keeps __proto__ as data without touching the prototype', () => {
    const value = read('{"__proto__":{"polluted":true}}') as Record<string, unknown>;
    expect(Object.getPrototypeOf(value)).toBeNull();
    expect(Object.keys(value)).toEqual(['__proto__']);
    expect(({} as Record<string, unknown>)['polluted']).toBeUndefined();
  });

  it('rejects what the host rejects, with its codes', () => {
    expect(codeOf('{"a":{"b":1,"b":2}}')).toBe('manifest.duplicate-key a.b');
    expect(codeOf(`{"a":1,"${esc('0061')}":1}`)).toBe('manifest.duplicate-key a');
    expect(codeOf(`["${esc('d83d')}"]`)).toBe('manifest.invalid-encoding');
    expect(codeOf(Buffer.from([0xef, 0xbb, 0xbf, 0x7b, 0x7d]))).toBe('manifest.invalid-encoding');
    expect(codeOf('[9007199254740992]')).toBe('manifest.malformed');
    expect(codeOf('[-9007199254740992]')).toBe('manifest.malformed');
    expect(codeOf('[9007199254740992.0]')).toBeUndefined();
    expect(codeOf('[1e999]')).toBe('manifest.malformed');
    expect(codeOf(Buffer.alloc(getLimits().manifest.maxManifestBytes + 1, 0x20))).toBe(
      'package.too-large manifest.json',
    );
  });
});

// ---------------------------------------------------------------------------- keys

describe('keygen', () => {
  it.skipIf(posixOnly)('writes an owner-only PKCS#8 key and the key id, and prints only public facts', () => {
    const r = cli(['keygen', '--out', 'dev.key']);
    expect(r.code).toBe(0);
    const keyPath = join(dir, 'dev.key');
    expect(statSync(keyPath).mode & 0o777).toBe(0o600);
    const pem = readFileSync(keyPath, 'utf8');
    expect(pem).toMatch(/^-----BEGIN PRIVATE KEY-----\n[A-Za-z0-9+/]{64}\n-----END PRIVATE KEY-----\n$/);
    const key = signingKeyFromBytes(Buffer.from(pem));
    expect(readFileSync(`${keyPath}.pub`, 'utf8')).toBe(`${key.keyId}\n`);
    expect(r.out).toContain(`key id: ${key.keyId}`);
    expect(r.out).toContain(`public key: ${key.publicKey}`);
    expect(key.keyId).toMatch(/^ed25519:[A-Za-z0-9_-]{43}$/);
    const der = createPrivateKey(pem).export({ format: 'der', type: 'pkcs8' });
    expectNoMaterial(r.all, materialOf(der.subarray(16)));
    expect(r.all).not.toContain('BEGIN');
  });

  it('never replaces an existing file or follows a symlink', () => {
    writeFileSync(join(dir, 'taken.key'), 'old');
    let r = cli(['keygen', '--out', 'taken.key']);
    expect(r.code).toBe(1);
    expect(r.err).toMatch(/already exists; keygen never replaces a file/);
    expect(readFileSync(join(dir, 'taken.key'), 'utf8')).toBe('old');
    expect(existsSync(join(dir, 'taken.key.pub'))).toBe(false);

    const victim = join(dir, 'victim');
    writeFileSync(victim, 'keep');
    symlinkSync(victim, join(dir, 'link.key'));
    r = cli(['keygen', '--out', 'link.key']);
    expect(r.code).toBe(1);
    expect(readFileSync(victim, 'utf8')).toBe('keep');
    expect(lstatSync(join(dir, 'link.key')).isSymbolicLink()).toBe(true);

    // A dangling symlink is not followed either (O_EXCL fails on any existing name).
    symlinkSync(join(dir, 'nowhere'), join(dir, 'dangling.key'));
    r = cli(['keygen', '--out', 'dangling.key']);
    expect(r.code).toBe(1);
    expect(existsSync(join(dir, 'nowhere'))).toBe(false);
  });

  it('leaves no private key behind when the public file cannot be created', () => {
    writeFileSync(join(dir, 'a.key.pub'), 'taken');
    const r = cli(['keygen', '--out', 'a.key']);
    expect(r.code).toBe(1);
    expect(existsSync(join(dir, 'a.key'))).toBe(false);
    expect(readFileSync(join(dir, 'a.key.pub'), 'utf8')).toBe('taken');
  });

  it('needs --out and refuses unknown options', () => {
    expect(cli(['keygen']).code).toBe(2);
    expect(cli(['keygen']).err).toContain('keygen needs --out <file>');
    expect(cli(['keygen', '--out', 'x', '--force']).err).toContain('unknown option --force');
    expect(readdirSync(dir)).toEqual([]);
  });

  it('says plainly that Windows permissions are not restricted', () => {
    let out = '';
    let err = '';
    const code = run(['keygen', '--out', 'w.key'], { out: (t) => (out += t), err: (t) => (err += t) }, { cwd: dir, env: {} });
    expect(code).toBe(0);
    expect(out).toContain('key id:');
    expect(err).toBe('');
    // The Windows branch, forced through the library (POSIX modes do not apply there).
    const key = signingKeyFromBytes(readFileSync(join(dir, 'w.key')));
    expect(key.keyId.startsWith('ed25519:')).toBe(true);
    expect(readKeyFile(join(dir, 'w.key'), { platform: 'win32' }).warnings[0]).toMatch(
      /file permissions are not checked on Windows/,
    );
  });
});

describe('sign: key sources and hygiene', () => {
  const seed = testSeed('sdk sign hygiene key');
  const material = materialOf(seed);
  const pem = pemOf(seed);
  const key = signingKeyFromBytes(Buffer.from(seed.toString('hex')));

  /** Runs a command expected to fail and checks its whole output for key material. */
  function failing(args: string[], env: Record<string, string> = {}, extra: readonly string[] = []): CliResult {
    const r = cli(args, env);
    expect(r.code, r.all).not.toBe(0);
    expectNoMaterial(r.all, [...material, ...extra]);
    expect(r.all).not.toContain('PRIVATE KEY-----\n');
    return r;
  }

  it('signs with a key file in PEM or hex seed form and with the environment variable', () => {
    for (const [name, content] of [
      ['pem.key', pem],
      ['hex.key', `${seed.toString('hex')}\n`],
    ] as const) {
      const pkg = writePackage({}, name);
      writeKey(name.replace('.key', '.k'), content);
      const r = cli(['sign', pkg, '--key', name.replace('.key', '.k')]);
      expect(r.code, r.all).toBe(0);
      expect(r.out).toContain(`key id: ${key.keyId}`);
      expectNoMaterial(r.all, material);
    }
    const pkg = writePackage({}, 'env');
    const r = cli(['sign', pkg], { [KEY_ENV]: pem });
    expect(r.code, r.all).toBe(0);
    expectNoMaterial(r.all, material);
    // All three made the same deterministic signature.
    const sigs = ['pem.key', 'hex.key', 'env'].map((d) => readFileSync(join(dir, d, 'signature'), 'utf8'));
    expect(new Set(sigs).size).toBe(1);
  });

  it.skipIf(posixOnly)('refuses a key file readable or writable by group or others, saying how to fix it', () => {
    const pkg = writePackage();
    for (const mode of [0o640, 0o604, 0o644, 0o620, 0o602, 0o660]) {
      writeKey('dev.key', pem, mode);
      const r = failing(['sign', pkg, '--key', 'dev.key']);
      expect(r.err).toContain(`(mode ${mode.toString(8)})`);
      expect(r.err).toContain(`chmod 600 "${join(dir, 'dev.key')}"`);
      rmSync(join(dir, 'dev.key'));
    }
    expect(existsSync(join(pkg, 'signature'))).toBe(false);
    for (const mode of [0o600, 0o400]) {
      writeKey('ok.key', pem, mode);
      expect(cli(['sign', pkg, '--key', 'ok.key']).code).toBe(0);
      rmSync(join(dir, 'ok.key'), { force: true });
    }
  });

  it('explains how to provide a key when none is given (an empty variable counts as none)', () => {
    const pkg = writePackage();
    for (const env of [{}, { [KEY_ENV]: '' }]) {
      const r = failing(['sign', pkg], env);
      expect(r.err).toContain('--key');
      expect(r.err).toContain(KEY_ENV);
      expect(r.err).toContain('never accepted as a command-line value');
    }
  });

  it('refuses two key sources at once', () => {
    const pkg = writePackage();
    writeKey('dev.key', pem);
    const r = failing(['sign', pkg, '--key', 'dev.key'], { [KEY_ENV]: pem });
    expect(r.err).toContain(`both --key and ${KEY_ENV} are set`);
  });

  it('has no option that takes key material, and never echoes such a value', () => {
    const pkg = writePackage();
    const hex = seed.toString('hex');
    const b64 = Buffer.concat([PKCS8_PREFIX, seed]).toString('base64');
    for (const args of [
      ['sign', pkg, '--key-data', hex],
      ['sign', pkg, `--private-key=${b64}`],
      ['sign', pkg, '--seed', hex],
      ['sign', pkg, `--${hex}`],
      ['sign', pkg, '--key', hex],
      ['sign', pkg, '--key', pem],
      ['sign', hex],
      ['sign', pem],
      ['keygen', `--out=${hex}`, '--seed', hex],
    ]) {
      failing(args);
    }
    expect(readdirSync(dir).sort()).toEqual(['pkg']);
  });

  it('rejects malformed, wrong-length and wrong-type keys without quoting them', () => {
    const pkg = writePackage();
    const rsa = generateKeyPairSync('rsa', { modulusLength: 1024 });
    const ec = generateKeyPairSync('ec', { namedCurve: 'P-256' });
    const x25519 = generateKeyPairSync('x25519');
    const ed448 = generateKeyPairSync('ed448');
    const pemOfKey = (k: { privateKey: { export(o: object): string | Buffer } }): string =>
      k.privateKey.export({ format: 'pem', type: 'pkcs8' }).toString();
    const encrypted = createPrivateKey(pem)
      .export({ format: 'pem', type: 'pkcs8', cipher: 'aes-256-cbc', passphrase: 'TEST ONLY' })
      .toString();
    const hex = seed.toString('hex');
    const cases: [string, string, RegExp][] = [
      ['garbage', 'not a key at all\n', /not an Ed25519 private key/],
      ['short hex', hex.slice(0, 62), /not an Ed25519 private key/],
      ['long hex', `${hex}00`, /not an Ed25519 private key/],
      ['uppercase hex', hex.toUpperCase(), /not an Ed25519 private key/],
      ['truncated pem', pem.slice(0, 60), /not an Ed25519 private key/],
      ['pem with bad base64', pem.replace(/\n(.)/, '\n!'), /not an Ed25519 private key/],
      ['pem with trailing data', `${pem}extra`, /not an Ed25519 private key/],
      ['pem of a 31-byte seed', pem.replace('-----END', '').replace(/[A-Za-z0-9+/]{4}\n$/, ''), /not an Ed25519/],
      ['rsa', pemOfKey(rsa), /another algorithm/],
      ['ec', pemOfKey(ec), /another algorithm/],
      ['x25519', pemOfKey(x25519), /another algorithm/],
      ['ed448', pemOfKey(ed448), /another algorithm/],
      ['public key', createPrivateKey(pem).export({ format: 'pem', type: 'pkcs8' }).toString().replace(/PRIVATE/g, 'PUBLIC'), /another type/],
      ['encrypted', encrypted, /encrypted private keys are not supported/],
      ['empty', '', /not an Ed25519 private key/],
    ];
    for (const [label, content, message] of cases) {
      const extra = content
        .split(/[^A-Za-z0-9+/=_-]+/)
        .filter((f) => f.length >= 16 && !/^(BEGIN|END|PRIVATE|ENCRYPTED)/.test(f));
      writeKey('bad.key', content);
      const fromFile = failing(['sign', pkg, '--key', 'bad.key'], {}, extra);
      expect(fromFile.err, label).toMatch(message);
      if (content !== '') {
        const fromEnv = failing(['sign', pkg], { [KEY_ENV]: content }, extra);
        expect(fromEnv.err, label).toMatch(message);
        expect(fromEnv.err).toContain(`${KEY_ENV}:`);
      }
      // The library throws KeyError with the same safe message.
      expect(() => signingKeyFromBytes(Buffer.from(content)), label).toThrow(KeyError);
      rmSync(join(dir, 'bad.key'));
    }
    expect(existsSync(join(pkg, 'signature'))).toBe(false);
  });

  it('refuses directories, missing files and oversized files as keys', () => {
    const pkg = writePackage();
    mkdirSync(join(dir, 'keydir'), { mode: 0o700 });
    expect(failing(['sign', pkg, '--key', 'keydir']).err).toContain('is not a regular file');
    expect(failing(['sign', pkg, '--key', 'missing.key']).err).toContain('does not exist');
    writeKey('big.key', `${pem}${' '.repeat(5000)}`);
    expect(failing(['sign', pkg, '--key', 'big.key']).err).toContain('larger than 4096 bytes');
  });

  it('never echoes the key when the manifest is invalid, on every manifest failure path', () => {
    writeKey('dev.key', pem);
    const other = signingKeyFromBytes(Buffer.from(testSeed('sdk sign other key').toString('hex')));
    const failures: [string, () => string, RegExp][] = [
      ['invalid id and empty hash', () => writePackage({ id: 'My Plugin', bundle: { file: 'plugin.js', sha256: '' } }), /manifest.invalid-field/],
      ['missing hash', () => writePackage({ bundle: { file: 'plugin.js' } }), /package.hash-missing/],
      ['no bundle section', () => writePackage({ bundle: undefined }), /manifest.missing-field/],
      ['hash mismatch', () => writePackage({ bundle: { file: 'plugin.js', sha256: '0'.repeat(64) } }), /package.hash-mismatch/],
      ['bundle path', () => writePackage({ bundle: { file: '../plugin.js', sha256: '0'.repeat(64) } }), /package.bundle-path-invalid/],
      ['missing bundle', () => writePackage({ bundle: { file: 'gone.js', sha256: '0'.repeat(64) } }), /package.bundle-missing/],
      ['other key id', () => writePackage({ keyId: other.keyId }), /package.bad-signature.*sign with that key/],
      [
        'duplicate key',
        () => {
          const pkg = writePackage();
          writeFileSync(join(pkg, 'manifest.json'), '{"id":"a","id":"b"}');
          return pkg;
        },
        /manifest.duplicate-key/,
      ],
      [
        'not JSON',
        () => {
          const pkg = writePackage();
          writeFileSync(join(pkg, 'manifest.json'), '{');
          return pkg;
        },
        /manifest.malformed/,
      ],
      ['no manifest', () => join(dir, 'nothing-here'), /does not exist/],
      [
        'a file that is not an archive',
        () => {
          writeFileSync(join(dir, 'p.golpo'), 'zip');
          return join(dir, 'p.golpo');
        },
        /package\.unreadable: too short to be a zip archive/,
      ],
    ];
    for (const [label, make, message] of failures) {
      const target = make();
      for (const [args, env] of [
        [['sign', target, '--key', 'dev.key'], {}],
        [['sign', target], { [KEY_ENV]: pem }],
      ] as const) {
        const r = failing([...args], env);
        expect(r.err, label).toMatch(message);
      }
      if (existsSync(join(target, 'signature'))) throw new Error(`${label}: a signature was written`);
      rmSync(target, { recursive: true, force: true });
    }
  });

  it('writes no files other than the signature and the rewritten manifest', () => {
    const pkg = writePackage();
    writeKey('dev.key', pem);
    const before = readdirSync(dir).sort();
    expect(cli(['sign', pkg, '--key', 'dev.key']).code).toBe(0);
    expect(readdirSync(dir).sort()).toEqual(before);
    expect(readdirSync(pkg).sort()).toEqual(['manifest.json', 'plugin.js', 'signature']);
  });
});

// ---------------------------------------------------------------------------- signing

describe('sign: format and agreement with the app', () => {
  it('writes the signature file exactly as the app encodes it, over the canonical manifest', () => {
    const seed = testSeed('sdk sign format key');
    const key = signingKeyFromBytes(Buffer.from(seed.toString('hex')));
    const pkg = writePackage();
    writeKey('dev.key', seed.toString('hex'));
    const r = cli(['sign', pkg, '--key', 'dev.key']);
    expect(r.code, r.all).toBe(0);
    expect(r.out).toContain(`added keyId to ${join(pkg, 'manifest.json')}`);
    expect(r.out).toMatch(/bundle sha256: [0-9a-f]{64}/);
    const manifest = parseStrictJson(readFileSync(join(pkg, 'manifest.json'))) as JsonObject;
    expect(manifest['keyId']).toBe(key.keyId);
    const file = readFileSync(join(pkg, 'signature'), 'utf8');
    expect(file).toMatch(/^\{"keyId":"ed25519:[A-Za-z0-9_-]{43}","alg":"ed25519","sig":"[A-Za-z0-9_-]{86}"\}$/);
    const sig = Buffer.from((JSON.parse(file) as { sig: string }).sig, 'base64url');
    expect(Buffer.from(key.sign(canonicalJson(manifest)))).toEqual(sig);
    expect(file).toBe(new TextDecoder().decode(signatureFileBytes(key.keyId, sig)));
    // Signing again changes nothing (deterministic, keyId already present).
    expect(cli(['sign', join(pkg, 'manifest.json'), '--key', 'dev.key']).code).toBe(0);
    expect(readFileSync(join(pkg, 'signature'), 'utf8')).toBe(file);
  });

  it('derives the key id as the app does (ed25519: + unpadded base64url of the public key)', () => {
    for (const k of fixtureKeys) {
      expect(signingKeyFromBytes(Buffer.from(k.seedHex)).keyId).toBe(k.keyId);
    }
    expect(keyIdOf(new Uint8Array(32))).toBe(`ed25519:${'A'.repeat(43)}`);
  });

  it('re-signs every signed fixture package byte for byte like the Dart generator', () => {
    const good = JSON.parse(readFileSync(join(FIXTURES, 'good.json'), 'utf8')) as { items: { file: string }[] };
    let signed = 0;
    for (const { file } of good.items) {
      const entries = readZipEntries(readFileSync(join(FIXTURES, file)));
      const manifestBytes = entries.get('manifest.json');
      expect(manifestBytes, file).toBeDefined();
      const manifest = parseStrictJson(manifestBytes as Buffer) as JsonObject;
      const signature = entries.get('signature');
      if (signature === undefined) {
        expect(manifest['keyId'], file).toBeUndefined();
        continue;
      }
      const seed = fixtureKeys.find((k) => k.keyId === manifest['keyId']);
      expect(seed, file).toBeDefined();
      const key = signingKeyFromBytes(Buffer.from(seed?.seedHex ?? ''));
      expect(Buffer.from(signManifest(manifest, key).signatureFile), file).toEqual(signature);
      signed++;
    }
    expect(signed).toBeGreaterThanOrEqual(10);
  });

  it('refuses to sign a manifest naming another key', () => {
    const key = signingKeyFromBytes(Buffer.from(testSeed('a').toString('hex')));
    expect(() => signManifest({ keyId: 'ed25519:x' }, key)).toThrow(/keyId must be the signing key's id/);
  });

  // The committed SDK-signed sample that packages/golpo_plugin_host/test/install/
  // sdk_signed_sample_test.dart verifies with the app's installer. Regenerate with
  // `npm run fixtures:sdk-sample`; this test fails when the committed files are stale.
  it('SDK-signed sample is current', () => {
    const work = join(dir, 'sample');
    mkdirSync(work);
    const signer = fixtureKey('golpo TEST ONLY unknown publisher key');
    const bundle = Buffer.from('// TEST ONLY sample bundle, signed by the plugin SDK (REF-108).\nexport default {};\n');
    writeFileSync(join(work, 'plugin.js'), bundle);
    // Deliberately not canonical: tabs, member order, escapes, numbers in several spellings.
    const manifest = [
      '{',
      '\t"version": "1.0.0",',
      `\t"keyId": "${signer.keyId}",`,
      `\t"bundle": { "sha256": "${sha256Hex(bundle)}", "file": "plugin.js" },`,
      '\t"permissions": { "secureStorage": false, "network": [ "catalog.example.org" ] },',
      '\t"apiVersion": "1.0",',
      '\t"capabilities": [ "search" ],',
      '\t"author": { "url": "https://example.org", "name": "Example Author" },',
      `\t"description": "TEST ONLY sample signed by the plugin SDK: ${esc('00e9')}\u{e8} ${esc('d83d')}${esc('de00')} \\"quoted\\" \\\\ \\/",`,
      `\t"x-sample": { "b": [ 1.50, 1E2, -0, 9007199254740991, 1e21 ], "${esc('20ac')}": "euro", "a": null },`,
      '\t"name": "SDK Signed Sample",',
      '\t"id": "org.example.sdksigned"',
      '}',
      '',
    ].join('\n');
    writeFileSync(join(work, 'manifest.json'), manifest);
    const keyFile = writeKey('sample.key', signer.seedHex);
    const r = cli(['sign', work, '--key', keyFile]);
    expect(r.code, r.all).toBe(0);
    const files = ['manifest.json', 'plugin.js', 'signature'];
    if (process.env['GOLPO_WRITE_SDK_SAMPLE'] === '1') {
      mkdirSync(SAMPLE_DIR, { recursive: true });
      for (const f of files) copyFileSync(join(work, f), join(SAMPLE_DIR, f));
    }
    for (const f of files) {
      expect(readFileSync(join(SAMPLE_DIR, f)), `${f} is stale: run npm run fixtures:sdk-sample`).toEqual(
        readFileSync(join(work, f)),
      );
    }
    expect(readdirSync(SAMPLE_DIR).sort()).toEqual(['README.md', ...files].sort());
  });
});
