// The app's package verification, ported from
// packages/golpo_plugin_host/lib/src/install/package_verifier.dart, package_integrity.dart and
// signature_file.dart (REF-109), run after the archive reader (archive.ts).
//
// Check order, as in the app: strict manifest read, hash declarations, manifest validation
// (every manifest error is reported at once), signature, then the bundle and icon hashes. The
// first failing stage stops verification, so the errors are those of that stage.
//
// What is signed: the RFC 8785 canonical form of the manifest exactly as the strict reader
// decoded it, as UTF-8. Classification (the app's, without its keyring):
//   * a well-formed `signature` file that verifies for the manifest's `keyId` -> signed by that key
//     (the app installs it as first-party only when the key is in its keyring, otherwise unverified);
//   * no signature file and no `keyId` in the manifest -> unsigned (unverified);
//   * anything else is `package.bad-signature` and never downgrades to unsigned: a malformed
//     signature file, a signature that does not verify, a signature without a manifest `keyId`,
//     differing key ids, a manifest naming a key whose signature file is missing (stripped).
import { createHash } from 'node:crypto';
import { makeError, type PackageError } from '../manifest/errors.js';
import type { PluginManifest } from '../manifest/parse.js';
import { decodeStrictJson, type JsonObject, type JsonValue, StrictJsonError } from '../manifest/strict-json.js';
import { validateManifestJson } from '../manifest/validate.js';
import { getLimits } from '../policy/limits.js';
import { CanonicalJsonError, canonicalJson } from '../sign/canonical-json.js';
import { parseStrictJson, StrictJsonError as SignStrictJsonError } from '../sign/strict-json.js';
import { ArchiveError, manifestFileNames, type PackageFiles, readArchive, SIGNATURE_ENTRY } from './archive.js';
import { ED25519_PUBLIC_KEY_BYTES, ED25519_SIGNATURE_BYTES, isAcceptableEd25519PublicKey, verifyEd25519Strict } from './ed25519-strict.js';

const KEY_ID_PREFIX = 'ed25519:';
const KEY_ID_LENGTH = 51;
const BASE64URL = /^[A-Za-z0-9_-]*$/;
const SHA256_HEX = /^[0-9a-f]{64}$/;

/** How a package is signed. The trust level the app assigns also depends on its keyring (first-party keys). */
export type PackageTrust = { readonly kind: 'unsigned' } | { readonly kind: 'signed'; readonly keyId: string };

export interface VerifiedFiles {
  readonly manifest: PluginManifest;
  readonly trust: PackageTrust;
  readonly bundle: { readonly file: string; readonly bytes: number; readonly sha256: string };
  readonly icon?: { readonly file: string; readonly bytes: number; readonly sha256: string };
}

export type FilesVerdict =
  | ({ readonly ok: true } & VerifiedFiles)
  | { readonly ok: false; readonly errors: readonly PackageError[] };

/** Decodes unpadded base64url that must encode exactly `length` bytes in its one canonical spelling, or null. */
function decodeBase64UrlUnpadded(text: string, length: number): Buffer | null {
  const expectedChars = Math.floor((length * 4 + 2) / 3);
  if (text.length !== expectedChars || !BASE64URL.test(text)) return null;
  const bytes = Buffer.from(text, 'base64url');
  if (bytes.length !== length) return null;
  return bytes.toString('base64url') === text ? bytes : null;
}

/** The public key a key id names, or null when it is not exactly a well-formed id of an acceptable key. */
export function publicKeyOfKeyId(keyId: string): Buffer | null {
  if (keyId.length !== KEY_ID_LENGTH || !keyId.startsWith(KEY_ID_PREFIX)) return null;
  const bytes = decodeBase64UrlUnpadded(keyId.slice(KEY_ID_PREFIX.length), ED25519_PUBLIC_KEY_BYTES);
  return bytes !== null && isAcceptableEd25519PublicKey(bytes) ? bytes : null;
}

const badSignature = (detail: string): PackageError => makeError('package.bad-signature', { field: SIGNATURE_ENTRY, detail });

interface SignatureFile {
  readonly keyId: string;
  readonly publicKey: Buffer;
  readonly signature: Buffer;
}

/** Parses a `signature` file strictly; returns the reason on any deviation from the format. */
function parseSignatureFile(bytes: Uint8Array): SignatureFile | string {
  const max = getLimits().package.maxSignatureBytes;
  if (bytes.length > max) return 'the signature file is too large';
  let json: JsonValue;
  try {
    json = decodeStrictJson(bytes, { maxBytes: max, maxDepth: 1 });
  } catch (e) {
    if (e instanceof StrictJsonError) return 'the signature file is not strict JSON';
    throw e;
  }
  if (!(json instanceof Map)) return 'the signature file is not a JSON object';
  if (json.size !== 3 || !json.has('keyId') || !json.has('alg') || !json.has('sig')) {
    return 'the signature file must hold exactly keyId, alg and sig';
  }
  const keyId = json.get('keyId');
  const alg = json.get('alg');
  const sig = json.get('sig');
  if (typeof keyId !== 'string' || typeof alg !== 'string' || typeof sig !== 'string') return 'keyId, alg and sig must be strings';
  if (alg !== 'ed25519') return 'unsupported signature algorithm';
  const publicKey = publicKeyOfKeyId(keyId);
  if (publicKey === null) return 'keyId is not a well-formed key id of an acceptable Ed25519 key';
  const signature = decodeBase64UrlUnpadded(sig, ED25519_SIGNATURE_BYTES);
  if (signature === null) return 'sig is not a canonical unpadded base64url Ed25519 signature';
  return { keyId, publicKey, signature };
}

/** `package.hash-missing` / `manifest.invalid-field` for the `bundle` and `icon` sections' `sha256` (checked before manifest validation). */
function hashDeclarationErrors(manifest: JsonObject): PackageError[] {
  const errors: PackageError[] = [];
  for (const section of ['bundle', 'icon']) {
    const value = manifest.get(section);
    if (!(value instanceof Map)) continue;
    const sha = value.get('sha256');
    if (sha === undefined || sha === null) {
      errors.push(makeError('package.hash-missing', { field: `${section}.sha256`, detail: `the ${section} declares no SHA-256` }));
    } else if (typeof sha === 'string' && !SHA256_HEX.test(sha)) {
      errors.push(
        makeError('manifest.invalid-field', { field: `${section}.sha256`, detail: 'expected 64 lowercase hexadecimal digits' }),
      );
    }
  }
  return errors;
}

const sha256Hex = (bytes: Uint8Array): string => createHash('sha256').update(bytes).digest('hex');

/** Verifies the signature stage; returns the trust or the error. */
function checkSignature(files: PackageFiles, manifest: PluginManifest, canonical: Uint8Array): PackageTrust | PackageError {
  const manifestKeyId = manifest.keyId;
  if (manifestKeyId !== undefined && publicKeyOfKeyId(manifestKeyId) === null) {
    return makeError('manifest.invalid-field', { field: 'keyId', detail: 'not a well-formed key id of an acceptable Ed25519 key' });
  }
  if (files.signature === undefined) {
    if (manifestKeyId !== undefined) return badSignature('the manifest names a signing key but the package has no signature');
    return { kind: 'unsigned' };
  }
  const parsed = parseSignatureFile(files.signature);
  if (typeof parsed === 'string') return badSignature(parsed);
  if (manifestKeyId === undefined) return badSignature('the package is signed but its manifest names no key');
  if (manifestKeyId !== parsed.keyId) return badSignature('the signature file and the manifest name different keys');
  if (!verifyEd25519Strict(canonical, parsed.signature, parsed.publicKey)) {
    return badSignature('the signature does not verify for this manifest');
  }
  return { kind: 'signed', keyId: parsed.keyId };
}

/**
 * The app's `PackageVerifier` over the files of a package whose layout is already checked
 * (names, sizes, content: archive.ts). Never throws on bad input.
 */
export function verifyFiles(files: PackageFiles): FilesVerdict {
  const fail = (...errors: PackageError[]): FilesVerdict => ({ ok: false, errors });
  let json: JsonValue;
  try {
    json = decodeStrictJson(files.manifest);
  } catch (e) {
    if (e instanceof StrictJsonError) return fail(e.error);
    throw e;
  }
  if (!(json instanceof Map)) return fail(makeError('manifest.malformed', { detail: 'top level is not an object' }));

  let canonical: Uint8Array;
  try {
    canonical = canonicalJson(parseStrictJson(files.manifest));
  } catch (e) {
    if (e instanceof SignStrictJsonError || e instanceof CanonicalJsonError) {
      return fail(makeError('manifest.malformed', { detail: 'the manifest has no canonical form' }));
    }
    throw e;
  }

  const hashErrors = hashDeclarationErrors(json);
  if (hashErrors.length > 0) return fail(...hashErrors);

  const parsed = validateManifestJson(json);
  if (!parsed.ok) return fail(...parsed.errors);
  const manifest = parsed.manifest;

  const trust = checkSignature(files, manifest, canonical);
  if ('code' in trust) return fail(trust);

  const bundleHash = sha256Hex(files.bundle);
  if (bundleHash !== manifest.bundle.sha256) {
    return fail(
      makeError('package.hash-mismatch', { field: 'bundle.sha256', detail: 'the bundle does not match the SHA-256 its manifest declares' }),
    );
  }
  let icon: VerifiedFiles['icon'];
  if (manifest.icon !== undefined && files.icon !== undefined) {
    const iconHash = sha256Hex(files.icon);
    if (iconHash !== manifest.icon.sha256) {
      return fail(
        makeError('package.hash-mismatch', { field: 'icon.sha256', detail: 'the icon does not match the SHA-256 its manifest declares' }),
      );
    }
    icon = { file: manifest.icon.file, bytes: files.icon.length, sha256: iconHash };
  }
  return {
    ok: true,
    manifest,
    trust,
    bundle: { file: manifest.bundle.file, bytes: files.bundle.length, sha256: bundleHash },
    ...(icon === undefined ? {} : { icon }),
  };
}

/** The verdict of the app's installer pipeline (archive reader, then verifier) on an archive's bytes. */
export function verifyArchiveBytes(archive: Uint8Array): FilesVerdict {
  const read = readArchive(archive);
  if (!read.ok) return { ok: false, errors: [read.error] };
  return verifyFiles(read.files);
}

/**
 * The layout checks of the reader applied to files gathered from a directory (what `pack`
 * checks before it writes): the manifest's file names, then the same verification.
 */
export function verifyGatheredFiles(files: PackageFiles): FilesVerdict {
  try {
    manifestFileNames(files.manifest);
  } catch (e) {
    if (e instanceof ArchiveError) return { ok: false, errors: [e.error] };
    throw e;
  }
  return verifyFiles(files);
}
