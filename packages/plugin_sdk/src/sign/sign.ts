// Signing a plugin manifest the way the app verifies it (REF-108; add-plugin-runtime
// design D9; packages/golpo_plugin_host/lib/src/install/package_verifier.dart).
//
// What is signed: the RFC 8785 canonical form (canonical-json.ts) of the manifest
// exactly as the strict reader decodes `manifest.json`, every member included
// (unknown ones and `keyId`), as UTF-8 bytes. Nothing else: the bundle and icon
// are bound through `bundle.sha256` and `icon.sha256` inside those bytes.
//
// The manifest must name the signing key in `keyId`; the app refuses a signature
// whose key differs from the manifest's `keyId`.
//
// The `signature` file is one JSON object, byte for byte what the app's
// SignatureFile.encode writes: {"keyId":"ed25519:<43>","alg":"ed25519","sig":"<86>"}
// with the 64-byte signature in unpadded base64url and no trailing newline.
import { createHash } from 'node:crypto';
import { closeSync, constants, fstatSync, openSync, readFileSync, statSync, writeSync } from 'node:fs';
import { basename, dirname, join } from 'node:path';
import { getLimits } from '../policy/limits.js';
import { canonicalJson } from './canonical-json.js';
import { PATH_NOT_SHOWN, type SigningKey } from './keys.js';
import { type JsonObject, type JsonValue, parseStrictJson, StrictJsonError } from './strict-json.js';

/** The only signature algorithm. */
export const SIGNATURE_ALGORITHM = 'ed25519';

/** Name of the detached signature file beside `manifest.json`. */
export const SIGNATURE_FILE = 'signature';
export const MANIFEST_FILE = 'manifest.json';

/** A signing problem, with the app's error code where one applies. Never contains key material. */
export class SignError extends Error {
  override readonly name = 'SignError';
  constructor(
    readonly code: string,
    message: string,
    readonly field?: string,
  ) {
    super(message);
  }
}

/** The `signature` file bytes for `signature` (64 bytes) made by `keyId`. */
export function signatureFileBytes(keyId: string, signature: Uint8Array): Uint8Array {
  if (signature.length !== 64) throw new SignError('package.bad-signature', 'an Ed25519 signature is 64 bytes');
  const text = JSON.stringify({
    keyId,
    alg: SIGNATURE_ALGORITHM,
    sig: Buffer.from(signature).toString('base64url'),
  });
  return new TextEncoder().encode(text);
}

export interface SignedManifest {
  /** The bytes the signature covers. */
  readonly canonical: Uint8Array;
  /** The raw 64-byte signature. */
  readonly signature: Uint8Array;
  /** The `signature` file. */
  readonly signatureFile: Uint8Array;
}

const isObject = (v: JsonValue | undefined): v is JsonObject =>
  typeof v === 'object' && v !== null && !Array.isArray(v);

/** Signs a manifest object that already names `key` in `keyId`. */
export function signManifest(manifest: JsonObject, key: SigningKey): SignedManifest {
  if (manifest['keyId'] !== key.keyId) {
    throw new SignError(
      'package.bad-signature',
      `the manifest's keyId must be the signing key's id ${key.keyId}`,
      'keyId',
    );
  }
  const canonical = canonicalJson(manifest);
  const signature = key.sign(canonical);
  return { canonical, signature, signatureFile: signatureFileBytes(key.keyId, signature) };
}

const SHA256_HEX = /^[0-9a-f]{64}$/;

/**
 * The hash declaration rules the app applies before signature checks
 * (package_integrity.dart, checkHashDeclarations): a `bundle` or `icon` section
 * without `sha256` is `package.hash-missing`; a value that is not 64 lowercase hex
 * digits is `manifest.invalid-field`. The bundle section itself is required.
 */
export function checkHashDeclarations(manifest: JsonObject): SignError[] {
  const errors: SignError[] = [];
  if (!isObject(manifest['bundle'])) {
    errors.push(new SignError('manifest.missing-field', 'the manifest has no bundle section', 'bundle'));
  }
  for (const section of ['bundle', 'icon']) {
    const value = manifest[section];
    if (!isObject(value)) continue;
    const sha = value['sha256'];
    if (sha === undefined || sha === null) {
      errors.push(new SignError('package.hash-missing', `the ${section} declares no SHA-256`, `${section}.sha256`));
    } else if (typeof sha !== 'string' || !SHA256_HEX.test(sha)) {
      errors.push(
        new SignError(
          'manifest.invalid-field',
          `${section}.sha256 must be 64 lowercase hexadecimal digits (build the plugin to fill it in)`,
          `${section}.sha256`,
        ),
      );
    }
  }
  return errors;
}

/** A plain file name in the manifest's directory: no path separators, not `.` or `..`. */
function isPlainFileName(name: string): boolean {
  return name !== '' && name !== '.' && name !== '..' && !/[/\\\0]/.test(name) && !name.includes(':');
}

function checkFileHash(dir: string, manifest: JsonObject, section: 'bundle' | 'icon', maxBytes: number): void {
  const value = manifest[section];
  if (!isObject(value)) return;
  const file = value['file'];
  if (typeof file !== 'string' || !isPlainFileName(file)) {
    throw new SignError(
      section === 'bundle' ? 'package.bundle-path-invalid' : 'manifest.invalid-field',
      `${section}.file must be a file name in the manifest's directory`,
      `${section}.file`,
    );
  }
  const path = join(dir, file);
  let bytes: Buffer;
  try {
    if (!statSync(path).isFile()) throw new Error('not a file');
    if (statSync(path).size > maxBytes) {
      throw new SignError('package.too-large', `${section} file ${JSON.stringify(file)} is over ${maxBytes} bytes`);
    }
    bytes = readFileSync(path);
  } catch (error) {
    if (error instanceof SignError) throw error;
    throw new SignError(
      section === 'bundle' ? 'package.bundle-missing' : 'manifest.invalid-field',
      `${section} file ${JSON.stringify(file)} is missing beside the manifest`,
      `${section}.file`,
    );
  }
  const actual = createHash('sha256').update(bytes).digest('hex');
  if (actual !== value['sha256']) {
    throw new SignError(
      'package.hash-mismatch',
      `${section} file ${JSON.stringify(file)} does not match ${section}.sha256 (rebuild before signing)`,
      `${section}.sha256`,
    );
  }
}

/** Writes `data` to `path`, replacing a regular file but never following a symlink. */
function writeNoFollow(path: string, data: Uint8Array, mode: number): void {
  const flags = constants.O_WRONLY | constants.O_CREAT | constants.O_TRUNC | (constants.O_NOFOLLOW ?? 0);
  let fd: number;
  try {
    fd = openSync(path, flags, mode);
  } catch (error) {
    const code = (error as NodeJS.ErrnoException).code;
    throw new SignError('package.unreadable', `cannot write ${JSON.stringify(path)} (${code ?? 'error'})`);
  }
  try {
    if (!fstatSync(fd).isFile()) throw new SignError('package.unreadable', `${JSON.stringify(path)} is not a file`);
    let offset = 0;
    while (offset < data.length) offset += writeSync(fd, data, offset, data.length - offset);
  } finally {
    closeSync(fd);
  }
}

const sameBytes = (a: Uint8Array, b: Uint8Array): boolean =>
  a.length === b.length && a.every((byte, i) => byte === b[i]);

export interface KeyedManifest {
  /** The manifest as the app will read it back, naming the signing key. */
  readonly manifest: JsonObject;
  /** The bytes of the rewritten `manifest.json` when `keyId` had to be added; undefined when the manifest already named the key. */
  readonly rewritten?: Uint8Array;
}

/**
 * Makes sure the manifest names the signing key. A manifest without `keyId` gets it added and is
 * rewritten as two-space JSON (checked to read back to the same canonical form); one that names
 * another key is refused (a new key needs a rotation).
 */
export function withSigningKeyId(manifest: JsonObject, key: SigningKey): KeyedManifest {
  const declared = manifest['keyId'];
  if (declared === undefined) {
    const withKey = Object.assign(Object.create(null) as JsonObject, manifest, { keyId: key.keyId });
    const rewritten = new TextEncoder().encode(`${JSON.stringify(withKey, null, 2)}\n`);
    const cannot = (): SignError =>
      new SignError(
        'manifest.invalid-field',
        `the manifest cannot be rewritten without changing it; add "keyId": "${key.keyId}" by hand`,
        'keyId',
      );
    // Sign what the app will read back from the rewritten file, and make sure it is the same.
    let reread: JsonValue;
    try {
      reread = parseStrictJson(rewritten);
    } catch {
      throw cannot();
    }
    if (!isObject(reread) || !sameBytes(canonicalJson(reread), canonicalJson(withKey))) throw cannot();
    return { manifest: reread, rewritten };
  }
  if (declared !== key.keyId) {
    throw new SignError(
      'package.bad-signature',
      `the manifest names the key ${typeof declared === 'string' ? JSON.stringify(declared) : '(not a string)'} ` +
        `but the signing key is ${key.keyId}; sign with that key, or change keyId (a new key needs a rotation)`,
      'keyId',
    );
  }
  return { manifest };
}

export interface SignUnpackedOptions {
  /** A directory holding `manifest.json`, or the path of a manifest file. */
  readonly target: string;
  readonly key: SigningKey;
}

export interface SignUnpackedResult {
  readonly manifestPath: string;
  readonly signaturePath: string;
  readonly keyId: string;
  readonly bundleSha256: string;
  /** True when `keyId` was added to the manifest (the file was rewritten). */
  readonly addedKeyId: boolean;
}

/**
 * Signs an unpacked package: `manifest.json` with its bundle (and icon) beside it. Checks what
 * the app checks before it would accept the signature (strict JSON, hash declarations, file
 * hashes, `keyId`), adds `keyId` when the manifest has none (rewriting manifest.json as
 * two-space JSON), and writes `signature` beside the manifest.
 *
 * Full manifest validation (ids, capabilities, permissions) is `golpo-plugin validate`'s job
 * (task 1.6) and is not repeated here.
 */
export function signUnpacked(options: SignUnpackedOptions): SignUnpackedResult {
  const { key } = options;
  const limits = getLimits();
  let manifestPath = options.target;
  let isDirectory = false;
  try {
    isDirectory = statSync(manifestPath).isDirectory();
  } catch {
    throw new SignError('package.unreadable', `the package directory or manifest does not exist ${PATH_NOT_SHOWN}`);
  }
  if (isDirectory) manifestPath = join(manifestPath, MANIFEST_FILE);
  else if (manifestPath.endsWith('.golpo')) {
    throw new SignError(
      'package.unreadable',
      'a .golpo archive is signed with signArchive (`golpo-plugin sign <file>.golpo`), not as an unpacked directory',
    );
  }
  const dir = dirname(manifestPath);

  let bytes: Buffer;
  try {
    if (statSync(manifestPath).size > limits.manifest.maxManifestBytes) {
      throw new SignError(
        'package.too-large',
        `${basename(manifestPath)} is over ${limits.manifest.maxManifestBytes} bytes`,
        MANIFEST_FILE,
      );
    }
    bytes = readFileSync(manifestPath);
  } catch (error) {
    if (error instanceof SignError) throw error;
    throw new SignError('package.unreadable', `cannot read ${JSON.stringify(manifestPath)}`);
  }

  let manifest: JsonValue;
  try {
    manifest = parseStrictJson(bytes);
  } catch (error) {
    if (error instanceof StrictJsonError) throw new SignError(error.code, `manifest: ${error.message}`, error.field);
    throw error;
  }
  if (!isObject(manifest)) throw new SignError('manifest.malformed', 'manifest: top level is not an object');

  const hashErrors = checkHashDeclarations(manifest);
  if (hashErrors.length > 0) {
    throw new SignError(
      hashErrors[0]?.code ?? 'manifest.invalid-field',
      hashErrors.map((e) => `${e.code} (${e.field ?? ''}): ${e.message}`).join('; '),
      hashErrors[0]?.field,
    );
  }
  checkFileHash(dir, manifest, 'bundle', limits.package.maxPackageBytes);
  checkFileHash(dir, manifest, 'icon', limits.icon.maxIconBytes);

  const keyed = withSigningKeyId(manifest, key);
  if (keyed.rewritten !== undefined) {
    writeNoFollow(manifestPath, keyed.rewritten, 0o644);
    manifest = keyed.manifest;
  }
  const addedKeyId = keyed.rewritten !== undefined;

  const signed = signManifest(manifest, key);
  const signaturePath = join(dir, SIGNATURE_FILE);
  writeNoFollow(signaturePath, signed.signatureFile, 0o644);
  const bundle = manifest['bundle'] as JsonObject;
  return {
    manifestPath,
    signaturePath,
    keyId: key.keyId,
    bundleSha256: bundle['sha256'] as string,
    addedKeyId,
  };
}
