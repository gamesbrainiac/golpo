// The app's manifest rules for plugin authors: `golpo-plugin validate` and the
// SDK's later commands (build, pack, verify) share this module.
export { ANY_HOST, DomainAllowlist, DomainPattern, DomainPatternError, validateAllowlist } from './allowlist.js';
export { ERROR_CODES, type PackageError, type PackageErrorCode, makeError } from './errors.js';
export { normalizeHostName } from './host-name.js';
export type { Capability, ManifestValidator, PluginManifest, SettingField, SettingType } from './parse.js';
export { isPublicSuffix, publicSuffix } from './public-suffix.js';
export { decodeStrictJson, decodeStrictUtf8, JsonFloat, type JsonValue, StrictJsonError } from './strict-json.js';
export { type ManifestResult, validateManifestBytes, validateManifestJson } from './validate.js';
export { DEFAULT_VALIDATORS } from './validators.js';
export { checkApiCompatibility, HOST_API, parseApiVersion, parseSemanticVersion } from './versions.js';
