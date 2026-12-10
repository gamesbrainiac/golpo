// Packing and verifying `.golpo` archives (REF-109).
export {
  ArchiveError,
  type ArchiveEntry,
  crc32,
  isFlatPackageFileName,
  type PackageFiles,
  packageEntries,
  readArchive,
  type ReadResult,
  writeArchive,
} from './archive.js';
export { ED25519_PUBLIC_KEY_BYTES, ED25519_SIGNATURE_BYTES, isAcceptableEd25519PublicKey, verifyEd25519Strict } from './ed25519-strict.js';
export { pack, type PackOptions, type PackResult } from './pack.js';
export { type FilesVerdict, type PackageTrust, publicKeyOfKeyId, type VerifiedFiles, verifyArchiveBytes, verifyFiles } from './verify.js';
export { type DirectoryVerdict, fillMissingHashes, verifyDirectory, writeUnpackedDirectory } from './unpacked.js';
