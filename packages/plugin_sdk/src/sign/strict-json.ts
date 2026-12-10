// Strict reading of manifest bytes, the SDK twin of the host's
// packages/golpo_core/lib/src/plugins/strict_manifest_reader.dart (REF-108).
//
// The signature covers the canonical form of the manifest. If the SDK accepted
// input the app reads differently (a duplicate key where one reader keeps the
// first value and another the last, bytes one decoder repairs and another
// rejects), a signed manifest could mean two things. This reader accepts
// exactly what the host's reader accepts, with the same error codes:
//
// * at most maxManifestBytes bytes, else `package.too-large` (field `manifest.json`);
// * well-formed UTF-8 (RFC 3629) without a byte order mark, else
//   `manifest.invalid-encoding`;
// * RFC 8259 JSON only, else `manifest.malformed`: no comments, trailing
//   commas, NaN/Infinity, leading zeros, single quotes or trailing data;
// * no repeated member name at any depth, compared after unescaping, else
//   `manifest.duplicate-key` with the path of the repeated name as field;
// * no lone surrogate escape, else `manifest.invalid-encoding`;
// * integer literals (no fraction, no exponent) within 2^53-1 and finite
//   numbers, else `manifest.malformed`;
// * nesting of at most maxManifestDepth arrays and objects, the outermost
//   counting 1, else `manifest.malformed`.
//
// JSON.parse is not used: it keeps the last of duplicate keys and accepts
// lone surrogate escapes. Objects are created without a prototype, so a member
// named `__proto__` is an ordinary member (as in the host) and cannot change
// the object's prototype.
import { getLimits } from '../policy/limits.js';

/** The error codes of the strict reader (the host's PackageErrorCode spellings). */
export type StrictJsonCode =
  | 'package.too-large'
  | 'manifest.invalid-encoding'
  | 'manifest.malformed'
  | 'manifest.duplicate-key';

export type JsonValue = null | boolean | number | string | JsonValue[] | JsonObject;
export interface JsonObject {
  [key: string]: JsonValue;
}

/** A strict-read failure. `detail` describes the position, never the input bytes. */
export class StrictJsonError extends Error {
  override readonly name = 'StrictJsonError';
  constructor(
    readonly code: StrictJsonCode,
    readonly detail: string,
    readonly field?: string,
  ) {
    super(`${code}${field === undefined ? '' : ` (${field})`}: ${detail}`);
  }
}

export interface StrictJsonOptions {
  /** Largest accepted input in bytes; default the manifest limit. */
  readonly maxBytes?: number;
  /** Deepest accepted nesting; default the manifest limit. */
  readonly maxDepth?: number;
}

const utf8 = new TextDecoder('utf-8', { fatal: true, ignoreBOM: true });

/**
 * Decodes `bytes` as strict UTF-8 (RFC 3629), rejecting a leading byte order mark.
 * The WHATWG fatal decoder refuses exactly what RFC 3629 forbids: overlong forms,
 * encoded surrogates, code points above U+10FFFF and truncated sequences.
 */
export function decodeStrictUtf8(bytes: Uint8Array): string {
  if (bytes.length >= 3 && bytes[0] === 0xef && bytes[1] === 0xbb && bytes[2] === 0xbf) {
    throw new StrictJsonError('manifest.invalid-encoding', 'byte order mark at byte 0');
  }
  try {
    return utf8.decode(bytes);
  } catch {
    throw new StrictJsonError('manifest.invalid-encoding', 'the bytes are not well-formed UTF-8');
  }
}

/** Reads `bytes` strictly (see the module comment). Throws StrictJsonError. */
export function parseStrictJson(bytes: Uint8Array, options: StrictJsonOptions = {}): JsonValue {
  const manifest = getLimits().manifest;
  const maxBytes = options.maxBytes ?? manifest.maxManifestBytes;
  const maxDepth = options.maxDepth ?? manifest.maxManifestDepth;
  if (bytes.length > maxBytes) {
    throw new StrictJsonError(
      'package.too-large',
      `manifest is ${bytes.length} bytes, limit is ${maxBytes}`,
      'manifest.json',
    );
  }
  return new Parser(decodeStrictUtf8(bytes), maxDepth, manifest.maxSafeInteger).parseDocument();
}

const isDigit = (c: number): boolean => c >= 0x30 && c <= 0x39;

class Parser {
  private pos = 0;

  constructor(
    private readonly s: string,
    private readonly maxDepth: number,
    private readonly maxSafeInteger: number,
  ) {}

  private fail(why: string, code: StrictJsonCode = 'manifest.malformed', field?: string): never {
    throw new StrictJsonError(code, `${why} at offset ${this.pos}`, field);
  }

  parseDocument(): JsonValue {
    this.skipWhitespace();
    const value = this.value(0, '');
    this.skipWhitespace();
    if (this.pos !== this.s.length) this.fail('unexpected data after the JSON value');
    return value;
  }

  private skipWhitespace(): void {
    while (this.pos < this.s.length) {
      const c = this.s.charCodeAt(this.pos);
      if (c === 0x20 || c === 0x09 || c === 0x0a || c === 0x0d) this.pos++;
      else return;
    }
  }

  private peek(): number {
    if (this.pos >= this.s.length) this.fail('unexpected end of input');
    return this.s.charCodeAt(this.pos);
  }

  private expect(c: number, what: string): void {
    if (this.peek() !== c) this.fail(`expected ${what}`);
    this.pos++;
  }

  private value(depth: number, path: string): JsonValue {
    const c = this.peek();
    switch (c) {
      case 0x7b:
        return this.object(depth + 1, path);
      case 0x5b:
        return this.array(depth + 1, path);
      case 0x22:
        return this.string();
      case 0x74:
        this.literal('true');
        return true;
      case 0x66:
        this.literal('false');
        return false;
      case 0x6e:
        this.literal('null');
        return null;
      default:
        if (c === 0x2d || isDigit(c)) return this.number();
        return this.fail('unexpected character');
    }
  }

  private literal(word: string): void {
    if (!this.s.startsWith(word, this.pos)) this.fail('invalid literal');
    this.pos += word.length;
  }

  private checkDepth(depth: number): void {
    if (depth > this.maxDepth) this.fail(`nesting deeper than ${this.maxDepth}`);
  }

  private object(depth: number, path: string): JsonObject {
    this.checkDepth(depth);
    this.pos++; // {
    const map = Object.create(null) as JsonObject;
    const seen = new Set<string>();
    this.skipWhitespace();
    if (this.peek() === 0x7d) {
      this.pos++;
      return map;
    }
    for (;;) {
      this.skipWhitespace();
      if (this.peek() !== 0x22) this.fail('expected a string key');
      const keyStart = this.pos;
      const key = this.string();
      const field = path === '' ? key : `${path}.${key}`;
      if (seen.has(key)) {
        this.pos = keyStart;
        this.fail(`duplicate key "${key}"`, 'manifest.duplicate-key', field);
      }
      seen.add(key);
      this.skipWhitespace();
      this.expect(0x3a, '":"');
      this.skipWhitespace();
      map[key] = this.value(depth, field);
      this.skipWhitespace();
      const c = this.peek();
      this.pos++;
      if (c === 0x7d) return map;
      if (c !== 0x2c) {
        this.pos--;
        this.fail('expected "," or "}"');
      }
    }
  }

  private array(depth: number, path: string): JsonValue[] {
    this.checkDepth(depth);
    this.pos++; // [
    const list: JsonValue[] = [];
    this.skipWhitespace();
    if (this.peek() === 0x5d) {
      this.pos++;
      return list;
    }
    for (;;) {
      this.skipWhitespace();
      list.push(this.value(depth, `${path}[${list.length}]`));
      this.skipWhitespace();
      const c = this.peek();
      this.pos++;
      if (c === 0x5d) return list;
      if (c !== 0x2c) {
        this.pos--;
        this.fail('expected "," or "]"');
      }
    }
  }

  private string(): string {
    this.pos++; // opening quote
    const units: number[] = [];
    for (;;) {
      const c = this.peek();
      this.pos++;
      if (c === 0x22) break;
      if (c < 0x20) {
        this.pos--;
        this.fail('unescaped control character in string');
      }
      if (c !== 0x5c) {
        units.push(c);
        continue;
      }
      const e = this.peek();
      this.pos++;
      switch (e) {
        case 0x22:
        case 0x5c:
        case 0x2f:
          units.push(e);
          break;
        case 0x62:
          units.push(0x08);
          break;
        case 0x66:
          units.push(0x0c);
          break;
        case 0x6e:
          units.push(0x0a);
          break;
        case 0x72:
          units.push(0x0d);
          break;
        case 0x74:
          units.push(0x09);
          break;
        case 0x75:
          units.push(this.hex4());
          break;
        default:
          this.pos--;
          this.fail('invalid escape');
      }
    }
    this.checkSurrogates(units);
    let out = '';
    for (let i = 0; i < units.length; i += 4096) out += String.fromCharCode(...units.slice(i, i + 4096));
    return out;
  }

  private hex4(): number {
    if (this.pos + 4 > this.s.length) this.fail('truncated \\u escape');
    let v = 0;
    for (let k = 0; k < 4; k++) {
      const c = this.s.charCodeAt(this.pos + k);
      let d: number;
      if (c >= 0x30 && c <= 0x39) d = c - 0x30;
      else if (c >= 0x41 && c <= 0x46) d = c - 0x41 + 10;
      else if (c >= 0x61 && c <= 0x66) d = c - 0x61 + 10;
      else return this.fail('invalid \\u escape');
      v = (v << 4) | d;
    }
    this.pos += 4;
    return v;
  }

  /** Rejects lone surrogates produced by escapes (decoded UTF-8 text is always well formed). */
  private checkSurrogates(units: readonly number[]): void {
    for (let i = 0; i < units.length; i++) {
      const u = units[i] as number;
      if (u >= 0xd800 && u <= 0xdbff) {
        const next = units[i + 1];
        if (next !== undefined && next >= 0xdc00 && next <= 0xdfff) {
          i++;
          continue;
        }
        this.fail('lone surrogate', 'manifest.invalid-encoding');
      }
      if (u >= 0xdc00 && u <= 0xdfff) this.fail('lone surrogate', 'manifest.invalid-encoding');
    }
  }

  private atDigit(): boolean {
    return this.pos < this.s.length && isDigit(this.s.charCodeAt(this.pos));
  }

  private number(): number {
    const start = this.pos;
    if (this.s.charCodeAt(this.pos) === 0x2d) this.pos++;
    if (!this.atDigit()) this.fail('invalid number');
    if (this.s.charCodeAt(this.pos) === 0x30) {
      this.pos++;
      if (this.atDigit()) this.fail('leading zero in number');
    } else {
      while (this.atDigit()) this.pos++;
    }
    let integral = true;
    if (this.pos < this.s.length && this.s.charCodeAt(this.pos) === 0x2e) {
      integral = false;
      this.pos++;
      if (!this.atDigit()) this.fail('invalid fraction');
      while (this.atDigit()) this.pos++;
    }
    if (this.pos < this.s.length && (this.s.charCodeAt(this.pos) | 0x20) === 0x65) {
      integral = false;
      this.pos++;
      const sign = this.pos < this.s.length ? this.s.charCodeAt(this.pos) : 0;
      if (sign === 0x2b || sign === 0x2d) this.pos++;
      if (!this.atDigit()) this.fail('invalid exponent');
      while (this.atDigit()) this.pos++;
    }
    const literal = this.s.slice(start, this.pos);
    const value = Number(literal);
    if (integral) {
      // The host parses integer literals as exact integers; more than 16 digits is always
      // outside the safe range, and within 16 digits Number() is exact.
      const digits = literal.startsWith('-') ? literal.length - 1 : literal.length;
      if (digits > 16 || Math.abs(value) > this.maxSafeInteger) {
        this.pos = start;
        this.fail('integer outside the exactly representable range');
      }
      // The host reads "-0" as the integer 0.
      return value === 0 ? 0 : value;
    }
    if (!Number.isFinite(value)) {
      this.pos = start;
      this.fail('number out of range');
    }
    return value;
  }
}
