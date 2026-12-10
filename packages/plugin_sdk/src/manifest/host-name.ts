// Host name normalisation for the plugin network allowlist, ported from
// packages/golpo_core/lib/src/plugins/host_name.dart (see its long comment
// for what is and is not implemented of IDNA: a strict, fail-closed subset
// with no UTS #46 mapping).
//
// `normalizeHostName` turns a host name into the one form every comparison
// uses: lowercase ASCII, A-labels (`xn--...`) for internationalised labels, no
// trailing dot. Anything it cannot handle with certainty is rejected
// (undefined), never passed through.
//
// Unicode categories come from the JavaScript runtime's `\p{..}` data, the
// Dart side reads them from the Dart runtime's. They agree for every
// character the vectors pin; a character assigned in one Unicode version and
// not yet in the other is the one place the two could differ.
import { codePoints, fromCodePoints, punycodeDecode, punycodeEncode } from './punycode.js';

// DNS limits (RFC 1035 / RFC 5890), not plugin policy: they are not in policy/limits.json.
const MAX_LABEL_LENGTH = 63;
const MAX_NAME_LENGTH = 253;

/** Characters a host name may never contain: other URL parts, IPv6 brackets, escapes, whitespace, `*`. */
const STRUCTURAL = /[\s/\\:@?#%[\]*]/;

const LDH_LABEL = /^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?$/;
const ALLOWED_UNICODE = /^[\p{Ll}\p{Lo}\p{Lm}\p{Mn}\p{Mc}\p{Nd}]+$/u;
const STARTS_WITH_MARK = /^\p{M}/u;

/**
 * Code point ranges inside the allowed categories that UTS #46 maps to other
 * characters, plus the IDNA deviation characters.
 */
const MAPPED_RANGES: readonly (readonly [number, number])[] = [
  [0x00aa, 0x00aa],
  [0x00ba, 0x00ba],
  [0x00df, 0x00df],
  [0x02b0, 0x02ff],
  [0x03c2, 0x03c2],
  [0x1d2c, 0x1dbf],
  [0x200c, 0x200d],
  [0x2070, 0x209f],
  [0x2100, 0x214f],
  [0x2150, 0x218f],
  [0x2460, 0x24ff],
  [0x2c7c, 0x2c7d],
  [0x2d6f, 0x2d6f],
  [0x2f00, 0x2fdf],
  [0x3131, 0x318f],
  [0x3200, 0x33ff],
  [0xa69c, 0xa69d],
  [0xa770, 0xa770],
  [0xa7f2, 0xa7f4],
  [0xa7f8, 0xa7f9],
  [0xab5c, 0xab5f],
  [0xf900, 0xfaff],
  [0xfb00, 0xfdff],
  [0xfe00, 0xfe0f],
  [0xfe30, 0xfe4f],
  [0xfe50, 0xfe6f],
  [0xfe70, 0xfeff],
  [0xff00, 0xffef],
  [0x1d400, 0x1d7ff],
  [0x1e030, 0x1e08f],
  [0x1ee00, 0x1eeff],
  [0x1f100, 0x1f1ff],
  [0x2f800, 0x2fa1f],
  [0xe0000, 0xe0fff],
];

const isMapped = (c: number): boolean => MAPPED_RANGES.some(([lo, hi]) => c >= lo && c <= hi);

const isLdhChar = (c: number): boolean => (c >= 0x61 && c <= 0x7a) || (c >= 0x30 && c <= 0x39) || c === 0x2d;

/** Whether the label (lowercase ASCII part, at least one non-ASCII character) is a U-label in the supported subset. */
function validULabel(label: string): boolean {
  const runes = codePoints(label);
  if (runes.every((c) => c < 0x80)) return false;
  const nonAscii: number[] = [];
  for (const c of runes) {
    if (c < 0x80) {
      if (!isLdhChar(c)) return false;
    } else {
      if (isMapped(c)) return false;
      nonAscii.push(c);
    }
  }
  if (!ALLOWED_UNICODE.test(fromCodePoints(nonAscii))) return false;
  if (STARTS_WITH_MARK.test(label)) return false;
  if (runes[0] === 0x2d || runes[runes.length - 1] === 0x2d) return false;
  if (runes.length >= 4 && runes[2] === 0x2d && runes[3] === 0x2d) return false;
  return true;
}

/** Encodes a U-label (ASCII part already lowercase) to its `xn--` A-label, or undefined. */
export function toALabel(uLabel: string): string | undefined {
  if (!validULabel(uLabel)) return undefined;
  const encoded = punycodeEncode(uLabel);
  if (encoded === undefined) return undefined;
  const aLabel = `xn--${encoded}`;
  return aLabel.length > MAX_LABEL_LENGTH ? undefined : aLabel;
}

/** Decodes an `xn--` A-label (lowercase) to its U-label when it is the canonical encoding of a supported label. */
export function toULabel(aLabel: string): string | undefined {
  if (!aLabel.startsWith('xn--') || aLabel.length > MAX_LABEL_LENGTH) return undefined;
  const body = aLabel.substring(4);
  const unicode = punycodeDecode(body);
  if (unicode === undefined || !validULabel(unicode)) return undefined;
  if (punycodeEncode(unicode) !== body) return undefined;
  return unicode;
}

function normalizeLabel(label: string): string | undefined {
  if (label === '') return undefined;
  // Lowercase only ASCII; non-ASCII case is never folded.
  const lowered = fromCodePoints(codePoints(label).map((c) => (c >= 0x41 && c <= 0x5a ? c + 0x20 : c)));
  for (let i = 0; i < lowered.length; i++) {
    if (lowered.charCodeAt(i) >= 0x80) return toALabel(lowered);
  }
  if (lowered.length > MAX_LABEL_LENGTH || !LDH_LABEL.test(lowered)) return undefined;
  if (lowered.length >= 4 && lowered.substring(2, 4) === '--') {
    // Reserved LDH labels: only canonical A-labels are allowed.
    return toULabel(lowered) === undefined ? undefined : lowered;
  }
  return lowered;
}

/** The last label of a name a WHATWG URL parser treats as IPv4: all decimal digits, or `0x` and hex digits. */
const NUMERIC_LAST_LABEL = /^(?:[0-9]+|0x[0-9a-f]*)$/;

/**
 * Normalises a host to lowercase ASCII with A-labels and no trailing dot, or
 * returns undefined when it is not a host name this library accepts: empty
 * names and labels, more than one trailing dot, any URL delimiter, escape or
 * whitespace, IPv6 literals, names whose last label is numeric and labels
 * outside the supported IDNA subset. Single-label names are returned (the
 * allowlist rejects them as patterns).
 */
export function normalizeHostName(host: string): string | undefined {
  if (host === '' || host.length > MAX_NAME_LENGTH * 4) return undefined;
  if (STRUCTURAL.test(host)) return undefined;
  let name = host;
  if (name.endsWith('.')) name = name.substring(0, name.length - 1);
  if (name === '') return undefined;
  const out: string[] = [];
  for (const label of name.split('.')) {
    const normalized = normalizeLabel(label);
    if (normalized === undefined) return undefined;
    out.push(normalized);
  }
  if (NUMERIC_LAST_LABEL.test(out[out.length - 1] as string)) return undefined;
  const result = out.join('.');
  return result.length > MAX_NAME_LENGTH ? undefined : result;
}

/**
 * Whether the text is, or a URL parser would read it as, an IP address
 * literal: IPv4 in any WHATWG form, or IPv6 with or without brackets (two or
 * more colons, so `host:port` is not mistaken for one).
 */
export function looksLikeIpLiteral(text: string): boolean {
  let t = text.toLowerCase();
  if (t.startsWith('[') || t.split(':').length - 1 >= 2) return true;
  if (t.endsWith('.')) t = t.substring(0, t.length - 1);
  if (t === '') return false;
  const parts = t.split('.');
  return NUMERIC_LAST_LABEL.test(parts[parts.length - 1] as string);
}
