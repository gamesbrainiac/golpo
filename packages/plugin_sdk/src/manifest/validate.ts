// The manifest pipeline: bytes in, manifest or one-pass error list out. This
// is what the app's installer does with `manifest.json` bytes (strict read,
// then every manifest rule), ported from `validateManifest` in
// packages/golpo_core/lib/src/plugins/manifest_validators.dart and
// `readManifestBytes` in strict_manifest_reader.dart. It does not include the
// hash declaration check, the signature or the API compatibility state of the
// package pipeline (later tasks); `checkApiCompatibility` is exported for them.
import { makeError } from './errors.js';
import { identityErrors, DEFAULT_VALIDATORS } from './validators.js';
import { type ManifestParseResult, type ManifestValidator, parseManifestJson } from './parse.js';
import { decodeStrictJson, type JsonObject, type JsonValue, StrictJsonError, type StrictJsonOptions } from './strict-json.js';

export type ManifestResult = ManifestParseResult;

const STRUCTURAL_CODES: ReadonlySet<string> = new Set([
  'manifest.malformed',
  'manifest.missing-field',
  'manifest.invalid-field',
  'manifest.unknown-capability',
  'manifest.invalid-setting',
]);

const stringOrUndefined = (v: JsonValue | undefined): string | undefined => (typeof v === 'string' ? v : undefined);

/**
 * Parses a decoded manifest object and runs the validators (by default the
 * app's, in its reporting order).
 *
 * Structural errors stop the semantic validators, because they need a model.
 * So that a manifest with, say, a missing `version` and a malformed `id`
 * still reports both, identity rules are also applied to the raw fields when
 * parsing fails.
 */
export function validateManifestJson(
  json: JsonObject,
  validators: readonly ManifestValidator[] = DEFAULT_VALIDATORS,
): ManifestResult {
  const result = parseManifestJson(json, validators);
  if (result.ok || !result.errors.some((e) => STRUCTURAL_CODES.has(e.code))) return result;
  const author = json.get('author');
  const raw = identityErrors({
    id: stringOrUndefined(json.get('id')),
    name: stringOrUndefined(json.get('name')),
    description: stringOrUndefined(json.get('description')),
    authorName: author instanceof Map ? stringOrUndefined(author.get('name')) : undefined,
  });
  const known = new Set(result.errors.map((e) => `${e.code}\u0000${e.field ?? ''}\u0000${e.field === undefined}`));
  return {
    ok: false,
    errors: [
      ...result.errors,
      ...raw.filter((e) => !known.has(`${e.code}\u0000${e.field ?? ''}\u0000${e.field === undefined}`)),
    ],
  };
}

/**
 * The installer's manifest path: reads the bytes strictly (size, UTF-8 without
 * BOM, RFC 8259 JSON without duplicate keys, bounded depth, top level an
 * object), then applies every manifest rule and reports all errors at once.
 */
export function validateManifestBytes(bytes: Uint8Array, options: StrictJsonOptions = {}): ManifestResult {
  let decoded: JsonValue;
  try {
    decoded = decodeStrictJson(bytes, options);
  } catch (e) {
    if (e instanceof StrictJsonError) return { ok: false, errors: [e.error] };
    throw e;
  }
  if (!(decoded instanceof Map)) {
    return {
      ok: false,
      errors: [makeError('manifest.malformed', { detail: 'top level is not an object' })],
    };
  }
  return validateManifestJson(decoded);
}
