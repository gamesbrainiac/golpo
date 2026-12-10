// Signing a `.golpo` archive in place (REF-109): `golpo-plugin sign <file>.golpo`.
//
// The archive is read with the app's strict reader (a package the app would refuse is not signed),
// its manifest gets the signing key's id when it has none (the same rewrite `sign` does for an
// unpacked directory), the canonical manifest is signed, and the archive is written again with the
// new `manifest.json` and `signature` and the bundle and icon byte for byte as they were. Before
// the archive replaces the old one it is verified with the app's checks, signature included, so
// a signed archive that the app would reject (a bundle that does not match its hash, an invalid
// manifest) is never produced and the original stays untouched.
import { statSync } from 'node:fs';
import { type PackageFiles, packageEntries, readArchive, writeArchive } from '../package/archive.js';
import { FileProblem, readRegularFile, writeFileAtomic } from '../package/files.js';
import { verifyArchiveBytes } from '../package/verify.js';
import { getLimits } from '../policy/limits.js';
import type { SigningKey } from './keys.js';
import { SignError, signManifest, withSigningKeyId } from './sign.js';
import { type JsonObject, parseStrictJson, StrictJsonError } from './strict-json.js';

export interface SignArchiveOptions {
  /** The `.golpo` file to sign (replaced atomically). */
  readonly target: string;
  readonly key: SigningKey;
}

export interface SignArchiveResult {
  readonly archivePath: string;
  readonly keyId: string;
  readonly bundleSha256: string;
  /** True when `keyId` was added to the archive's manifest. */
  readonly addedKeyId: boolean;
  /** True when the archive was already signed (the signature was replaced). */
  readonly replacedSignature: boolean;
}

/**
 * The files of a package signed with `key`: the manifest gets the key's id when it has none, the
 * canonical manifest is signed and the `signature` replaces any existing one; the bundle and icon
 * are untouched. Shared by `sign` on an archive and `pack --sign`, so both give the same bytes.
 * Throws SignError (never with key material in the message).
 */
export function signPackageFiles(files: PackageFiles, key: SigningKey): { readonly files: PackageFiles; readonly addedKeyId: boolean } {
  let manifest: unknown;
  try {
    manifest = parseStrictJson(files.manifest);
  } catch (error) {
    if (error instanceof StrictJsonError) throw new SignError(error.code, `manifest: ${error.message}`, error.field);
    throw error;
  }
  if (typeof manifest !== 'object' || manifest === null || Array.isArray(manifest)) {
    throw new SignError('manifest.malformed', 'manifest: top level is not an object');
  }
  const keyed = withSigningKeyId(manifest as JsonObject, key);
  const signed = signManifest(keyed.manifest, key);
  return {
    files: { ...files, manifest: keyed.rewritten ?? files.manifest, signature: signed.signatureFile },
    addedKeyId: keyed.rewritten !== undefined,
  };
}

export function signArchive(options: SignArchiveOptions): SignArchiveResult {
  const { key, target } = options;
  let bytes: Buffer | undefined;
  try {
    if (!statSync(target).isFile()) throw new SignError('package.unreadable', 'the package is not a file');
    bytes = readRegularFile(target, getLimits().package.maxArchiveBytes, 'the archive');
  } catch (error) {
    if (error instanceof SignError) throw error;
    if (error instanceof FileProblem) throw new SignError(error.error.code, error.error.detail);
    throw new SignError('package.unreadable', 'the archive does not exist');
  }
  if (bytes === undefined) throw new SignError('package.unreadable', 'the archive does not exist');

  const read = readArchive(bytes);
  if (!read.ok) throw new SignError(read.error.code, read.error.detail, read.error.field);
  const files = read.files;

  const { files: signedFiles, addedKeyId } = signPackageFiles(files, key);
  const archive = writeArchive(packageEntries(signedFiles));
  const verdict = verifyArchiveBytes(archive);
  if (!verdict.ok) {
    const first = verdict.errors[0];
    const all = verdict.errors.map((e) => `${e.code}${e.field === undefined ? '' : ` (${e.field})`}: ${e.detail || e.message}`).join('; ');
    throw new SignError(
      first?.code ?? 'package.unreadable',
      `the archive would not pass the app's checks, so it was not signed: ${all}`,
      first?.field,
    );
  }
  try {
    writeFileAtomic(target, archive);
  } catch (error) {
    if (error instanceof FileProblem) throw new SignError(error.error.code, error.error.detail);
    throw error;
  }
  return {
    archivePath: target,
    keyId: key.keyId,
    bundleSha256: verdict.bundle.sha256,
    addedKeyId,
    replacedSignature: files.signature !== undefined,
  };
}
