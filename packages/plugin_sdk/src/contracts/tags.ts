// The tags a plugin puts on an item, such as "M4B" (API 1.4), ported from
// packages/golpo_core/lib/src/plugins/contracts/item_tags.dart: at most 3, each at most 16 code points of plain
// text. A bad tag is dropped with an issue that says why, never cut; the item always stays. The shared vectors
// (tools/plugin-fixtures/vectors/contracts.json) hold both implementations to the same verdicts.
import type { ApiVersion } from '../manifest/versions.js';
import { getLimits } from '../policy/limits.js';
import type { ObjectReader } from './reader.js';
import type { ContractReason } from './result.js';
import { readDisplayText, runes } from './text.js';

/** Whether a plugin that declares `declared` may send tags (API 1.4 or later of major 1). */
export const itemTagsAllowed = (declared: ApiVersion | undefined): boolean => declared?.major === 1n && declared.minor >= 4n;

/** The words of the app's own badges. Any tag with the word "credit" or "credits" is refused as well. */
const RESERVED: ReadonlySet<string> = new Set(['play', 'owned', 'in library', 'in your library', 'free', 'free text']);
const CREDIT_WORDS: ReadonlySet<string> = new Set(['credit', 'credits']);

/** Words that name a price or a currency on their own. */
const PRICE_WORDS: ReadonlySet<string> = new Set(
  (
    'price prices priced dollar dollars euro euros pound pounds cent cents yen yuan rupee rupees ruble rubles taka ' +
    'franc francs krona kronor krone kroner zloty usd eur gbp jpy cny inr bdt cad aud nzd chf sek nok dkk pln czk huf ' +
    'rub brl mxn krw zar sgd hkd aed'
  ).split(' '),
);
/** Currency abbreviations that count only beside a digit ("99 kr"). */
const PRICE_WORDS_BESIDE_DIGIT: ReadonlySet<string> = new Set(['kr', 'rs', 'zł', 'kč']);

/** The tags kept from the `tags` field of `r`, in the plugin's order. `allowed` is false for a plugin that declares an API below 1.4. */
export function readItemTags(r: ObjectReader, allowed: boolean): string[] {
  if (r.raw('tags') === undefined) return [];
  if (!allowed) {
    r.dropField('tags', 'needs-newer-api');
    return [];
  }
  const out: string[] = [];
  const seen = new Set<string>();
  for (const [i, raw] of (r.list('tags') ?? []).entries()) {
    const tag = readTag(raw, seen);
    if ('problem' in tag) {
      r.dropField(`tags[${i}]`, tag.problem);
      continue;
    }
    if (out.length >= getLimits().contracts.maxItemTags) {
      r.issues.push({ kind: 'truncated', path: r.fieldPath('tags'), reason: 'too-many', ...(r.index === undefined ? {} : { index: r.index }) });
      break;
    }
    seen.add(fold(tag.text));
    out.push(tag.text);
  }
  return out;
}

function readTag(raw: unknown, seen: ReadonlySet<string>): { readonly text: string } | { readonly problem: ContractReason } {
  if (typeof raw !== 'string') return { problem: 'wrong-type' };
  const { text, tooLong } = readDisplayText(raw, { maxLength: getLimits().contracts.itemTagMaxLength });
  if (text === undefined) return { problem: tooLong ? 'too-long' : 'empty' };
  const folded = fold(text);
  if (namesPrice(folded)) return { problem: 'price-tag' };
  if (isReserved(folded)) return { problem: 'reserved-tag' };
  if (seen.has(folded)) return { problem: 'duplicate-tag' };
  return { text };
}

/** `text` in lower case, code point by code point, with full-width ASCII as plain ASCII. */
function fold(text: string): string {
  let out = '';
  for (const c of runes(text)) {
    const char = String.fromCodePoint(c >= 0xff01 && c <= 0xff5e ? c - 0xfee0 : c);
    const lower = char.toLowerCase();
    out += runes(lower).length === 1 ? lower : char;
  }
  return out;
}

/** The runs of letters (and of digits, when `digits` is set), joined with one space; combining marks are left out. */
function words(folded: string, digits: boolean): string {
  let out = '';
  let gap = false;
  for (const char of folded) {
    if (/^\p{M}$/u.test(char)) continue;
    if (/^\p{L}$/u.test(char) || (digits && /^\p{N}$/u.test(char))) {
      if (gap && out !== '') out += ' ';
      gap = false;
      out += char;
    } else gap = true;
  }
  return out;
}

const isReserved = (folded: string): boolean =>
  RESERVED.has(words(folded, true)) ||
  words(folded, false)
    .split(' ')
    .some((w) => CREDIT_WORDS.has(w));

function namesPrice(folded: string): boolean {
  if (runes(folded).some(isCurrencySign) || /^[0-9]+[.,][0-9]{2}$/.test(folded)) return true;
  const all = words(folded, false).split(' ');
  return all.some((w) => PRICE_WORDS.has(w)) || (/[0-9]/.test(folded) && all.some((w) => PRICE_WORDS_BESIDE_DIGIT.has(w)));
}

const CURRENCY_SIGNS: ReadonlySet<number> = new Set([
  0x24, 0x58f, 0x60b, 0x7fe, 0x7ff, 0x9f2, 0x9f3, 0x9fb, 0xaf1, 0xbf9, 0xe3f, 0x17db, 0xa838, 0xfdfc, 0xfe69, 0xffe0, 0xffe1, 0xffe5, 0xffe6,
]);

/** The Unicode category Sc, written out so that the app and the SDK agree whatever Unicode version their engines know. */
const isCurrencySign = (c: number): boolean => CURRENCY_SIGNS.has(c) || (c >= 0xa2 && c <= 0xa5) || (c >= 0x20a0 && c <= 0x20cf);
