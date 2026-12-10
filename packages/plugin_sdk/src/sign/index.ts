// Canonical JSON, keys and signing (REF-108).
export { CanonicalJsonError, canonicalJson, canonicalJsonString, compareUtf16, formatJcsNumber } from './canonical-json.js';
export {
  KEY_ENV,
  KEY_ID_PREFIX,
  KeyError,
  keyIdOf,
  keygen,
  type KeygenOptions,
  type KeygenResult,
  type LoadedKey,
  readKeyFile,
  resolveSigningKey,
  type SigningKey,
  signingKeyFromBytes,
} from './keys.js';
export { signArchive, type SignArchiveOptions, type SignArchiveResult } from './archive.js';
export {
  checkHashDeclarations,
  SIGNATURE_ALGORITHM,
  SIGNATURE_FILE,
  SignError,
  signManifest,
  signUnpacked,
  type KeyedManifest,
  withSigningKeyId,
  type SignedManifest,
  type SignUnpackedOptions,
  type SignUnpackedResult,
  signatureFileBytes,
} from './sign.js';
export {
  decodeStrictUtf8,
  type JsonObject,
  type JsonValue,
  parseStrictJson,
  StrictJsonError,
  type StrictJsonCode,
} from './strict-json.js';
