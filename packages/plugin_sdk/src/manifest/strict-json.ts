// Strict reading of `manifest.json` bytes, ported from
// packages/golpo_core/lib/src/plugins/strict_manifest_reader.dart.
//
// The manifest hash and the publisher signature cover the canonical form of
// the manifest, so a reader that accepted input another reader interprets
// differently (a duplicate key, a repaired byte sequence) would let a signed
// manifest mean two things. This reader accepts exactly RFC 8259 JSON in
// strict UTF-8 and nothing else:
//
// - the bytes are well-formed UTF-8 (RFC 3629), with no byte order mark;
// - duplicate object keys are rejected at any depth, compared after
//   unescaping (`"a"` and `"a"` collide);
// - escaped lone surrogates are rejected;
// - no comments, trailing commas, NaN/Infinity, leading zeros or data after
//   the top-level value;
// - integers lie within the safe-integer range and other numbers are finite;
// - nesting is at most `maxManifestDepth` (the top-level object is depth 1).
//
// This module has no dependency on the manifest rules, so other SDK code that
// needs a strict JSON reader with duplicate-key detection can use it.
import { getLimits } from '../policy/limits.js';
import { makeError, type PackageError, type PackageErrorCode } from './errors.js';

/** A JSON number written with a fraction or exponent (Dart `double`; an integer literal is a plain `number`). */
export class JsonFloat {
  constructor(readonly value: number) {}
}

export type JsonValue = null | boolean | number | string | JsonFloat | JsonValue[] | JsonObject;
export type JsonObject = Map<string, JsonValue>;

/** A strict-read failure, carrying the error to report. */
export class StrictJsonError extends Error {
  override readonly name = 'StrictJsonError';
  constructor(readonly error: PackageError) {
    super(`${error.code}: ${error.detail}`);
  }
}

export interface StrictJsonOptions {
  /** Defaults to the manifest limit of policy/limits.json. */
  maxBytes?: number;
  maxDepth?: number;
  maxSafeInteger?: number;
}

function fromUnits(units: readonly number[]): string {
  const chunk = 8192;
  let out = '';
  for (let i = 0; i < units.length; i += chunk) {
    out += String.fromCharCode(...units.slice(i, i + chunk));
  }
  return out;
}

/**
 * Decodes bytes as strict UTF-8 (RFC 3629), rejecting a leading byte order
 * mark. Throws StrictJsonError with `manifest.invalid-encoding`.
 */
export function decodeStrictUtf8(bytes: Uint8Array): string {
  const fail = (offset: number, why: string): never => {
    throw new StrictJsonError(makeError('manifest.invalid-encoding', { detail: `${why} at byte ${offset}` }));
  };
  if (bytes.length >= 3 && bytes[0] === 0xef && bytes[1] === 0xbb && bytes[2] === 0xbf) fail(0, 'byte order mark');
  const units: number[] = [];
  let i = 0;
  while (i < bytes.length) {
    const b0 = bytes[i] as number;
    if (b0 < 0x80) {
      units.push(b0);
      i += 1;
      continue;
    }
    // Lead byte ranges and the allowed range of the first continuation byte
    // (RFC 3629 section 4), which excludes overlong forms, surrogates and
    // code points above U+10FFFF.
    let length: number;
    let lo = 0x80;
    let hi = 0xbf;
    if (b0 >= 0xc2 && b0 <= 0xdf) {
      length = 2;
    } else if (b0 >= 0xe0 && b0 <= 0xef) {
      length = 3;
      if (b0 === 0xe0) lo = 0xa0;
      if (b0 === 0xed) hi = 0x9f;
    } else if (b0 >= 0xf0 && b0 <= 0xf4) {
      length = 4;
      if (b0 === 0xf0) lo = 0x90;
      if (b0 === 0xf4) hi = 0x8f;
    } else {
      return fail(i, `invalid lead byte 0x${b0.toString(16)}`);
    }
    if (i + length > bytes.length) fail(i, 'truncated sequence');
    let cp = b0 & (0xff >> (length + 1));
    for (let k = 1; k < length; k++) {
      const b = bytes[i + k] as number;
      const min = k === 1 ? lo : 0x80;
      const max = k === 1 ? hi : 0xbf;
      if (b < min || b > max) fail(i + k, 'invalid continuation byte');
      cp = (cp << 6) | (b & 0x3f);
    }
    if (cp >= 0x10000) {
      const v = cp - 0x10000;
      units.push(0xd800 | (v >> 10), 0xdc00 | (v & 0x3ff));
    } else {
      units.push(cp);
    }
    i += length;
  }
  return fromUnits(units);
}

/**
 * Decodes bytes as strict JSON (see the module comment). Objects become
 * `Map`s (so a key such as `__proto__` is just a key), literals with a
 * fraction or exponent become JsonFloat. Throws StrictJsonError on any
 * violation: `package.too-large`, `manifest.invalid-encoding`,
 * `manifest.duplicate-key` or `manifest.malformed`.
 */
export function decodeStrictJson(bytes: Uint8Array, options: StrictJsonOptions = {}): JsonValue {
  const limits = getLimits().manifest;
  const maxBytes = options.maxBytes ?? limits.maxManifestBytes;
  const maxDepth = options.maxDepth ?? limits.maxManifestDepth;
  const maxSafeInteger = options.maxSafeInteger ?? limits.maxSafeInteger;
  if (bytes.length > maxBytes) {
    throw new StrictJsonError(
      makeError('package.too-large', {
        field: 'manifest.json',
        detail: `manifest is ${bytes.length} bytes, limit is ${maxBytes}`,
      }),
    );
  }
  return new Parser(decodeStrictUtf8(bytes), maxDepth, maxSafeInteger).parseDocument();
}

const isDigit = (c: number): boolean => c >= 0x30 && c <= 0x39;

class Parser {
  private pos = 0;

  constructor(
    private readonly s: string,
    private readonly maxDepth: number,
    private readonly maxSafeInteger: number,
  ) {}

  private fail(why: string, code: PackageErrorCode = 'manifest.malformed', field?: string): never {
    throw new StrictJsonError(makeError(code, { field, detail: `${why} at offset ${this.pos}` }));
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
    this.pos++;
    const map: JsonObject = new Map();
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
      if (map.has(key)) {
        this.pos = keyStart;
        this.fail(`duplicate key "${key}"`, 'manifest.duplicate-key', field);
      }
      this.skipWhitespace();
      this.expect(0x3a, '":"');
      this.skipWhitespace();
      map.set(key, this.value(depth, field));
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
    this.pos++;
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
    this.pos++;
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
    return fromUnits(units);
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

  /** Rejects lone surrogates produced by `\u` escapes (literal text is already well formed UTF-8). */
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

  private number(): number | JsonFloat {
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
      if (this.pos < this.s.length && (this.s.charCodeAt(this.pos) === 0x2b || this.s.charCodeAt(this.pos) === 0x2d)) {
        this.pos++;
      }
      if (!this.atDigit()) this.fail('invalid exponent');
      while (this.atDigit()) this.pos++;
    }
    const literal = this.s.substring(start, this.pos);
    if (integral) {
      // More than 16 digits is always outside the safe range.
      const digits = literal.startsWith('-') ? literal.length - 1 : literal.length;
      const value = digits <= 16 ? Number(literal) : undefined;
      if (value === undefined || Math.abs(value) > this.maxSafeInteger) {
        this.pos = start;
        this.fail('integer outside the exactly representable range');
      }
      return value;
    }
    const value = Number(literal);
    if (!Number.isFinite(value)) {
      this.pos = start;
      this.fail('number out of range');
    }
    return new JsonFloat(value);
  }
}
