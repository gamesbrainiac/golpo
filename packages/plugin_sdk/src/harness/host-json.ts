// JSON as the app's host writes it (task REF-113), for the mock host's quota
// accounting: `host.storage` counts the UTF-8 bytes of a value "as compact
// JSON", and the app's compact JSON is Dart's `jsonEncode` of the value the
// runtime decoded from the sandbox's JSON text (plugin_storage_service.dart).
//
// The sandbox writes numbers with JavaScript's Number::toString (golpo_qjs.c
// `ser_number`). Dart reads an integer literal as an `int` when it fits in 64
// bits and as a `double` otherwise, and writes an integral double below 1e21
// with a trailing ".0". So a plugin value 1e20 (sent as
// "100000000000000000000") is stored as "100000000000000000000.0", two bytes
// more than JSON.stringify gives. Strings, booleans, null, arrays and objects
// are written exactly as JSON.stringify writes them (the same escapes; lone
// surrogates never get here: they are refused first). The shared vectors
// (`host-services.json`, "byte accounting of numbers") pin this.

import { Buffer } from 'node:buffer';

const INT64_MIN = -(2n ** 63n);
const INT64_MAX = 2n ** 63n - 1n;

/** A finite number as Dart's jsonEncode writes it after reading the sandbox's text for it. */
function hostNumber(n: number): string {
  const text = JSON.stringify(n); // "0" for -0, like the sandbox
  if (!Number.isInteger(n) || /[e.]/.test(text)) return text;
  const big = BigInt(text);
  return big < INT64_MIN || big > INT64_MAX ? `${text}.0` : text;
}

/** The compact JSON text the host stores for `value` (a JSON value from the sandbox). */
export function hostJsonText(value: unknown): string {
  if (value === null) return 'null';
  switch (typeof value) {
    case 'boolean':
      return value ? 'true' : 'false';
    case 'number':
      return hostNumber(value);
    case 'string':
      return JSON.stringify(value);
    case 'object':
      if (Array.isArray(value)) return `[${value.map(hostJsonText).join(',')}]`;
      return `{${Object.entries(value as Record<string, unknown>)
        .map(([k, v]) => `${JSON.stringify(k)}:${hostJsonText(v)}`)
        .join(',')}}`;
    default:
      throw new TypeError(`not a JSON value: ${typeof value}`);
  }
}

/** UTF-8 byte length of `text` (well-formed text: lone surrogates are refused before this is asked). */
export function utf8Length(text: string): number {
  return Buffer.byteLength(text, 'utf8');
}

/** Whether `s` has a lone surrogate (plugin_storage_service.dart `_hasLoneSurrogate`). */
export function hasLoneSurrogate(s: string): boolean {
  for (let i = 0; i < s.length; i++) {
    const c = s.charCodeAt(i);
    if (c >= 0xd800 && c <= 0xdbff) {
      const next = s.charCodeAt(i + 1);
      if (next >= 0xdc00 && next <= 0xdfff) {
        i++;
        continue;
      }
      return true;
    }
    if (c >= 0xdc00 && c <= 0xdfff) return true;
  }
  return false;
}

/**
 * Whether `v` is a JSON value the host stores (plugin_storage_service.dart `_isJson`): null, booleans, finite
 * numbers, strings and member names without lone surrogates, arrays and plain objects, no node deeper than
 * `maxDepth` (the value itself is depth 0).
 */
export function isHostJson(v: unknown, maxDepth: number, depth = 0): boolean {
  if (depth > maxDepth) return false;
  if (v === null || typeof v === 'boolean') return true;
  if (typeof v === 'number') return Number.isFinite(v);
  if (typeof v === 'string') return !hasLoneSurrogate(v);
  if (Array.isArray(v)) return v.every((e) => isHostJson(e, maxDepth, depth + 1));
  if (typeof v === 'object' && Object.getPrototypeOf(v) === Object.prototype) {
    return Object.entries(v as Record<string, unknown>).every(([k, e]) => !hasLoneSurrogate(k) && isHostJson(e, maxDepth, depth + 1));
  }
  return false;
}
