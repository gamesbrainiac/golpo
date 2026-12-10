// Punycode (RFC 3492), the encoding behind IDNA A-labels (`xn--...`), ported
// from packages/golpo_core/lib/src/plugins/punycode.dart.
//
// Both directions work on whole labels without the `xn--` prefix and return
// undefined instead of throwing on anything they cannot represent (overflow,
// invalid digits, code points above U+10FFFF or in the surrogate range), so
// callers fail closed.

const BASE = 36;
const T_MIN = 1;
const T_MAX = 26;
const SKEW = 38;
const DAMP = 700;
const INITIAL_BIAS = 72;
const INITIAL_N = 0x80;
const DELIMITER = 0x2d;

/** Largest value an intermediate may reach (RFC 3492 section 6.4; the reference implementation's 32-bit limit). */
const MAX_INT = 0x7fffffff;

const div = (a: number, b: number): number => Math.floor(a / b);

function adapt(delta: number, numPoints: number, firstTime: boolean): number {
  let d = firstTime ? div(delta, DAMP) : delta >> 1;
  d += div(d, numPoints);
  let k = 0;
  while (d > ((BASE - T_MIN) * T_MAX) >> 1) {
    d = div(d, BASE - T_MIN);
    k += BASE;
  }
  return k + div((BASE - T_MIN + 1) * d, d + SKEW);
}

const digitToChar = (d: number): number => (d < 26 ? 0x61 + d : 0x30 + d - 26);

function charToDigit(c: number): number | undefined {
  if (c >= 0x30 && c <= 0x39) return c - 0x30 + 26;
  if (c >= 0x41 && c <= 0x5a) return c - 0x41;
  if (c >= 0x61 && c <= 0x7a) return c - 0x61;
  return undefined;
}

const isScalar = (c: number): boolean => c >= 0 && c <= 0x10ffff && (c < 0xd800 || c > 0xdfff);

const threshold = (k: number, bias: number): number => (k <= bias ? T_MIN : k >= bias + T_MAX ? T_MAX : k - bias);

/** The code points of a string (a lone surrogate is one code point, as in Dart `runes`). */
export function codePoints(text: string): number[] {
  return Array.from(text, (ch) => ch.codePointAt(0) as number);
}

/** Builds a string from code points; lone surrogates are kept as single units. */
export function fromCodePoints(points: readonly number[]): string {
  let out = '';
  for (let i = 0; i < points.length; i += 4096) {
    out += String.fromCodePoint(...points.slice(i, i + 4096));
  }
  return out;
}

/**
 * Encodes the Unicode label as Punycode (lowercase digits, no `xn--` prefix),
 * or returns undefined when it cannot be encoded. Basic (ASCII) code points
 * are copied as given, so callers lowercase them first.
 */
export function punycodeEncode(input: string): string | undefined {
  const cps = codePoints(input);
  if (!cps.every(isScalar)) return undefined;
  const out: number[] = cps.filter((c) => c < 0x80);
  const basicCount = out.length;
  let handled = basicCount;
  if (basicCount > 0) out.push(DELIMITER);

  let n = INITIAL_N;
  let delta = 0;
  let bias = INITIAL_BIAS;
  while (handled < cps.length) {
    let m = MAX_INT;
    for (const c of cps) if (c >= n && c < m) m = c;
    if (m - n > div(MAX_INT - delta, handled + 1)) return undefined;
    delta += (m - n) * (handled + 1);
    n = m;
    for (const c of cps) {
      if (c < n) {
        if (++delta > MAX_INT) return undefined;
      }
      if (c === n) {
        let q = delta;
        for (let k = BASE; ; k += BASE) {
          const t = threshold(k, bias);
          if (q < t) break;
          out.push(digitToChar(t + ((q - t) % (BASE - t))));
          q = div(q - t, BASE - t);
        }
        out.push(digitToChar(q));
        bias = adapt(delta, handled + 1, handled === basicCount);
        delta = 0;
        handled++;
      }
    }
    delta++;
    n++;
  }
  return String.fromCharCode(...out);
}

/**
 * Decodes the Punycode input (no `xn--` prefix) to a Unicode label, or
 * returns undefined when it is not valid Punycode. Uppercase digits are
 * accepted as RFC 3492 allows; callers that need the canonical form re-encode
 * the result and compare.
 */
export function punycodeDecode(input: string): string | undefined {
  const units: number[] = [];
  for (let i = 0; i < input.length; i++) units.push(input.charCodeAt(i));
  if (units.some((c) => c >= 0x80)) return undefined;
  const b = units.lastIndexOf(DELIMITER);
  const out: number[] = b > 0 ? units.slice(0, b) : [];
  let n = INITIAL_N;
  let i = 0;
  let bias = INITIAL_BIAS;
  let pos = b > 0 ? b + 1 : 0;
  while (pos < units.length) {
    const oldI = i;
    let w = 1;
    for (let k = BASE; ; k += BASE) {
      if (pos >= units.length) return undefined;
      const digit = charToDigit(units[pos++] as number);
      if (digit === undefined) return undefined;
      if (digit > div(MAX_INT - i, w)) return undefined;
      i += digit * w;
      const t = threshold(k, bias);
      if (digit < t) break;
      if (w > div(MAX_INT, BASE - t)) return undefined;
      w *= BASE - t;
    }
    const length = out.length + 1;
    bias = adapt(i - oldI, length, oldI === 0);
    if (div(i, length) > MAX_INT - n) return undefined;
    n += div(i, length);
    i %= length;
    if (!isScalar(n) || n < INITIAL_N) return undefined;
    out.splice(i, 0, n);
    i++;
  }
  return fromCodePoints(out);
}
