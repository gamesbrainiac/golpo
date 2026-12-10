// Display-string sanitising and the shared value rules of the result contracts, ported from
// packages/golpo_core/lib/src/plugins/contracts/contract_text.dart (REF-114). The shared vectors
// (tools/plugin-fixtures/vectors/contracts.json) hold both implementations to the same verdicts.
import { getLimits } from '../policy/limits.js';

export type TextShape = 'single-line' | 'multi-line';

function isStripped(c: number): boolean {
  if (c < 0x20) return c < 0x09 || c > 0x0d;
  return (
    c === 0x7f ||
    (c >= 0x80 && c <= 0x9f) ||
    c === 0x00ad ||
    c === 0x061c ||
    c === 0x180e ||
    (c >= 0x200b && c <= 0x200f) ||
    (c >= 0x2028 && c <= 0x202e) ||
    (c >= 0x2060 && c <= 0x206f) ||
    (c >= 0xd800 && c <= 0xdfff) ||
    (c >= 0xfdd0 && c <= 0xfdef) ||
    c === 0xfeff ||
    (c >= 0xfff9 && c <= 0xfffb) ||
    (c & 0xfffe) === 0xfffe ||
    (c >= 0xe0000 && c <= 0xe0fff)
  );
}

/** The code points of `text` (a lone surrogate counts as one), as Dart's `String.runes`. */
export function runes(text: string): number[] {
  const out: number[] = [];
  for (let i = 0; i < text.length; i++) {
    const c = text.codePointAt(i) as number;
    out.push(c);
    if (c > 0xffff) i++;
  }
  return out;
}

const fromRunes = (cs: readonly number[]): string => {
  let out = '';
  for (const c of cs) out += String.fromCodePoint(c);
  return out;
};

/** Dart's `String.trim` set: Unicode White_Space and the byte order mark. */
function isDartSpace(c: number): boolean {
  return (
    (c >= 0x09 && c <= 0x0d) ||
    c === 0x20 ||
    c === 0x85 ||
    c === 0xa0 ||
    c === 0x1680 ||
    (c >= 0x2000 && c <= 0x200a) ||
    c === 0x2028 ||
    c === 0x2029 ||
    c === 0x202f ||
    c === 0x205f ||
    c === 0x3000 ||
    c === 0xfeff
  );
}

function trimmed(text: string, left: boolean, right: boolean): string {
  const cs = runes(text);
  let a = 0;
  let b = cs.length;
  if (left) while (a < b && isDartSpace(cs[a] as number)) a++;
  if (right) while (b > a && isDartSpace(cs[b - 1] as number)) b--;
  return fromRunes(cs.slice(a, b));
}

const needsCleaning = (text: string): boolean => runes(text).some((c) => isStripped(c) || (c >= 0x09 && c <= 0x0d));

/** `raw` cleaned for display and trimmed; undefined when the result is empty. */
export function sanitizeDisplayText(raw: string, shape: TextShape = 'single-line'): string | undefined {
  const cs = runes(raw);
  let out = '';
  for (let i = 0; i < cs.length; i++) {
    const c = cs[i] as number;
    if (c === 0x0d) {
      if (i + 1 < cs.length && cs[i + 1] === 0x0a) continue;
      out += shape === 'multi-line' ? '\n' : ' ';
    } else if (c === 0x0a) {
      out += shape === 'multi-line' ? '\n' : ' ';
    } else if (c === 0x09 || c === 0x0b || c === 0x0c) {
      out += ' ';
    } else if (!isStripped(c)) {
      out += String.fromCodePoint(c);
    }
  }
  const result = trimmed(out, true, true);
  return result === '' ? undefined : result;
}

export interface TextOutcome {
  readonly text: string | undefined;
  readonly truncated: boolean;
  readonly tooLong: boolean;
}

/** Sanitises `raw` and applies `maxLength` (code points); over-long text is cut when `truncate` is set, else refused. */
export function readDisplayText(
  raw: string,
  options: { readonly maxLength: number; readonly shape?: TextShape; readonly truncate?: boolean },
): TextOutcome {
  const { maxLength, shape = 'single-line', truncate = false } = options;
  const factor = getLimits().contracts.rawLengthFactor;
  if (raw.length > maxLength * factor && !truncate) return { text: undefined, truncated: false, tooLong: true };
  const input = truncate && raw.length > maxLength * factor ? raw.substring(0, maxLength * factor) : raw;
  const clean = sanitizeDisplayText(input, shape);
  if (clean === undefined) return { text: undefined, truncated: false, tooLong: false };
  const cs = runes(clean);
  if (cs.length <= maxLength) return { text: clean, truncated: false, tooLong: false };
  if (!truncate) return { text: undefined, truncated: false, tooLong: true };
  return { text: trimmed(fromRunes(cs.slice(0, maxLength)), false, true), truncated: true, tooLong: false };
}

/** Whether `id` is acceptable as an opaque id: non-empty, bounded, unchanged by sanitising. */
export function isValidOpaqueId(id: string, maxLength: number = getLimits().contracts.idMaxLength): boolean {
  if (id === '' || id.length > maxLength * 2) return false;
  if (runes(id).length > maxLength) return false;
  if (needsCleaning(id)) return false;
  return id === trimmed(id, true, true);
}

/** Lowercase ASCII BCP 47 syntax check and canonical case, or undefined. */
export function canonicalLanguageTag(tag: string): string | undefined {
  if (tag === '' || tag.length > getLimits().contracts.languageMaxLength) return undefined;
  const parts = tag.split('-');
  const first = parts[0] as string;
  if (!/^[A-Za-z]{2,3}$/.test(first)) return undefined;
  const out: string[] = [first.toLowerCase()];
  let i = 1;
  if (i < parts.length && /^[A-Za-z]{4}$/.test(parts[i] as string)) {
    const s = parts[i] as string;
    out.push(`${(s[0] as string).toUpperCase()}${s.substring(1).toLowerCase()}`);
    i++;
  }
  if (i < parts.length && /^(?:[A-Za-z]{2}|[0-9]{3})$/.test(parts[i] as string)) {
    out.push((parts[i] as string).toUpperCase());
    i++;
  }
  for (; i < parts.length; i++) {
    if (!/^(?:[A-Za-z0-9]{5,8}|[0-9][A-Za-z0-9]{3})$/.test(parts[i] as string)) return undefined;
    out.push((parts[i] as string).toLowerCase());
  }
  return out.join('-');
}

const daysIn = (year: number, month: number): number => new Date(Date.UTC(year, month, 0)).getUTCDate();

/** A release date `YYYY`, `YYYY-MM` or `YYYY-MM-DD` with a real calendar date, as written; or undefined. */
export function parseReleaseDate(text: string): string | undefined {
  const m = /^([0-9]{4})(?:-([0-9]{2})(?:-([0-9]{2}))?)?$/.exec(text);
  if (m === null) return undefined;
  const { minYear, maxYear } = getLimits().contracts;
  const year = Number(m[1]);
  const month = m[2] === undefined ? undefined : Number(m[2]);
  const day = m[3] === undefined ? undefined : Number(m[3]);
  if (year < minYear || year > maxYear) return undefined;
  if (month !== undefined && (month < 1 || month > 12)) return undefined;
  if (day !== undefined && (day < 1 || day > daysIn(year, month as number))) return undefined;
  return text;
}

const TIMESTAMP = /^([0-9]{4})-([0-9]{2})-([0-9]{2})T([0-9]{2}):([0-9]{2}):([0-9]{2})(?:\.([0-9]{1,9}))?(Z|[+-][0-9]{2}:[0-9]{2})$/;

/**
 * An RFC 3339 timestamp with a mandatory `Z` or `+hh:mm` offset as UTC milliseconds (fractions cut to
 * milliseconds), or undefined (years outside the contract's range, impossible dates and times).
 */
export function parseContractTimestamp(text: string): number | undefined {
  const { timestampMaxLength, minYear, maxYear } = getLimits().contracts;
  if (text.length > timestampMaxLength) return undefined;
  const m = TIMESTAMP.exec(text);
  if (m === null) return undefined;
  const year = Number(m[1]);
  const month = Number(m[2]);
  const day = Number(m[3]);
  const hour = Number(m[4]);
  const minute = Number(m[5]);
  const second = Number(m[6]);
  if (year < minYear || year > maxYear) return undefined;
  if (month < 1 || month > 12) return undefined;
  if (hour > 23 || minute > 59 || second > 59) return undefined;
  if (day < 1 || day > daysIn(year, month)) return undefined;
  let offsetMinutes = 0;
  const zone = m[8] as string;
  if (zone !== 'Z') {
    const oh = Number(zone.substring(1, 3));
    const om = Number(zone.substring(4, 6));
    if (oh > 23 || om > 59) return undefined;
    offsetMinutes = (oh * 60 + om) * (zone[0] === '-' ? -1 : 1);
  }
  const fraction = m[7] ?? '';
  const millis = fraction === '' ? 0 : Number(fraction.padEnd(3, '0').substring(0, 3));
  return Date.UTC(year, month - 1, day, hour, minute, second, millis) - offsetMinutes * 60_000;
}

/** A UTC millisecond time as the text Dart's `DateTime.toIso8601String` writes for a UTC time. */
export const isoTimestamp = (ms: number): string => new Date(ms).toISOString();
