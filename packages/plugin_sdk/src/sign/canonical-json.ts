// RFC 8785 JSON Canonicalization Scheme (JCS), the SDK twin of the host's
// packages/golpo_core/lib/src/plugins/canonical_json.dart (REF-108).
//
// The publisher signature covers these bytes, so the SDK and the app must
// produce them identically (proven by tools/plugin-fixtures/vectors/canonical.json
// and by re-signing the committed fixture packages, test/sign.test.ts):
//
// * object members sorted by the UTF-16 code units of their names (RFC 8785
//   3.2.3), not by code point or locale;
// * no insignificant whitespace;
// * strings with only the mandatory escapes: quote, backslash, the five short
//   forms \b \t \n \f \r, other controls below U+0020 as lowercase \u00xx,
//   everything else (DEL, U+2028, non-ASCII, astral characters) literal;
// * numbers as ECMAScript Number.prototype.toString (RFC 8785 3.2.2.3 adopts
//   exactly that algorithm, so JavaScript's String(number) is the reference),
//   negative zero as 0;
// * UTF-8 output.
//
// Values JCS cannot represent are rejected with CanonicalJsonError rather than
// changed: NaN and infinities, strings with lone surrogates, undefined,
// bigint, symbols, functions, cycles and objects other than arrays and plain
// objects. Unlike JSON.stringify nothing is dropped or converted silently.
//
// The range rule for integers (2^53-1) belongs to reading text, where an
// integer literal can be told from a fraction; parseStrictJson applies it like
// the host's reader. A JavaScript number is always an IEEE double, so every
// finite number here has an exact JCS form.

export class CanonicalJsonError extends Error {
  override readonly name = 'CanonicalJsonError';
}

const where = (path: string): string => (path === '' ? 'the top level' : path);

/** Orders strings by their UTF-16 code units, as RFC 8785 section 3.2.3 requires. */
export function compareUtf16(a: string, b: string): number {
  const n = Math.min(a.length, b.length);
  for (let i = 0; i < n; i++) {
    const d = a.charCodeAt(i) - b.charCodeAt(i);
    if (d !== 0) return d;
  }
  return a.length - b.length;
}

/** Formats a finite number as RFC 8785 requires (ECMAScript Number::toString, radix 10). */
export function formatJcsNumber(value: number): string {
  if (!Number.isFinite(value)) throw new CanonicalJsonError(`number ${String(value)} has no JSON form`);
  if (value === 0) return '0'; // also negative zero
  return String(value);
}

const HEX = '0123456789abcdef';

function writeString(s: string, path: string): string {
  let out = '"';
  for (let i = 0; i < s.length; i++) {
    const c = s.charCodeAt(i);
    switch (c) {
      case 0x22:
        out += '\\"';
        break;
      case 0x5c:
        out += '\\\\';
        break;
      case 0x08:
        out += '\\b';
        break;
      case 0x09:
        out += '\\t';
        break;
      case 0x0a:
        out += '\\n';
        break;
      case 0x0c:
        out += '\\f';
        break;
      case 0x0d:
        out += '\\r';
        break;
      default:
        if (c < 0x20) {
          out += `\\u00${HEX[c >> 4] as string}${HEX[c & 0xf] as string}`;
        } else if (c >= 0xd800 && c <= 0xdbff) {
          const next = i + 1 < s.length ? s.charCodeAt(i + 1) : 0;
          if (next < 0xdc00 || next > 0xdfff) {
            throw new CanonicalJsonError(`string at ${where(path)} contains a lone surrogate`);
          }
          out += s[i] as string;
          out += s[i + 1] as string;
          i++;
        } else if (c >= 0xdc00 && c <= 0xdfff) {
          throw new CanonicalJsonError(`string at ${where(path)} contains a lone surrogate`);
        } else {
          out += s[i] as string;
        }
    }
  }
  return `${out}"`;
}

function isPlainObject(value: object): value is Record<string, unknown> {
  const proto: unknown = Object.getPrototypeOf(value);
  return proto === null || proto === Object.prototype;
}

function write(value: unknown, path: string, open: Set<object>): string {
  if (value === null) return 'null';
  switch (typeof value) {
    case 'boolean':
      return value ? 'true' : 'false';
    case 'number':
      if (!Number.isFinite(value)) {
        throw new CanonicalJsonError(`number ${String(value)} at ${where(path)} has no JSON form`);
      }
      return formatJcsNumber(value);
    case 'string':
      return writeString(value, path);
    case 'object':
      break;
    default:
      throw new CanonicalJsonError(`value of type ${typeof value} at ${where(path)} has no JSON form`);
  }
  if (open.has(value)) throw new CanonicalJsonError(`value at ${where(path)} contains itself`);
  open.add(value);
  try {
    if (Array.isArray(value)) {
      const parts: string[] = [];
      for (let i = 0; i < value.length; i++) {
        if (!(i in value)) throw new CanonicalJsonError(`array at ${where(path)} has a hole at ${i}`);
        parts.push(write(value[i], `${path}[${i}]`, open));
      }
      return `[${parts.join(',')}]`;
    }
    if (!isPlainObject(value)) {
      throw new CanonicalJsonError(`object at ${where(path)} is not a plain object`);
    }
    if (Object.getOwnPropertySymbols(value).length > 0) {
      throw new CanonicalJsonError(`object at ${where(path)} has a symbol key`);
    }
    const keys = Object.keys(value).sort(compareUtf16);
    const parts = keys.map((key) => {
      const child = path === '' ? key : `${path}.${key}`;
      return `${writeString(key, child)}:${write(value[key], child, open)}`;
    });
    return `{${parts.join(',')}}`;
  } finally {
    open.delete(value);
  }
}

/** The RFC 8785 canonical form of `value` as a string. Throws CanonicalJsonError. */
export function canonicalJsonString(value: unknown): string {
  return write(value, '', new Set());
}

/** The RFC 8785 canonical form of `value` as UTF-8 bytes. Throws CanonicalJsonError. */
export function canonicalJson(value: unknown): Uint8Array {
  // canonicalJsonString rejects lone surrogates, so the UTF-8 encoding is lossless.
  return new TextEncoder().encode(canonicalJsonString(value));
}
