// Search over the frozen catalogue index (design D13, task 4.8). Pure: no request and no storage use.
// The index is split into rows and folded search keys on the first search after a load and kept in module scope.
import type { TextFormatOffer, TextItem, TextSearchPage } from '@golpoaudio/plugin-sdk/contracts';
import { CATALOGUE } from './catalogue/index.generated';

export const PAGE_SIZE = 25;
const MAX_TOKENS = 8;

interface Row {
  readonly id: string;
  readonly title: string;
  readonly authors: readonly string[];
  readonly language: string;
  /** Folded title. */
  readonly t: string;
  /** Folded authors, joined by a space. */
  readonly a: string;
  /** Folded title and authors. */
  readonly k: string;
}

let rows: Row[] | undefined;
/** Every `k` joined by a line break, and where each row starts in it: lets the native `indexOf` do the scanning. */
let big = '';
let starts: number[] = [];

/** Unicode NFD without combining marks, lower case. */
export function fold(text: string): string {
  return text.normalize('NFD').replace(/\p{M}/gu, '').toLowerCase();
}

function tokensOf(text: string): string[] {
  return fold(text).split(/\s+/u).filter((t) => t !== '').slice(0, MAX_TOKENS);
}

function load(): Row[] {
  if (rows !== undefined) return rows;
  const lines = CATALOGUE.split('\n');
  const built: Row[] = [];
  // Line 0 is the format header `golpo-gutenberg-index 1`.
  for (let i = 1; i < lines.length; i++) {
    const [id, title, authors, language] = lines[i].split('\t');
    if (id === undefined || title === undefined || language === undefined) continue;
    const t = fold(title);
    const a = fold(authors ?? '');
    built.push({ id, title, authors: authors ? authors.split(' | ') : [], language, t, a, k: `${t} ${a}` });
  }
  starts = new Array<number>(built.length);
  let at = 0;
  for (let i = 0; i < built.length; i++) {
    starts[i] = at;
    at += built[i].k.length + 1;
  }
  big = built.map((r) => r.k).join('\n');
  rows = built;
  return built;
}

let known: Set<string> | undefined;

/** Whether the frozen index lists this ebook id. */
export function hasEbook(id: string): boolean {
  known ??= new Set(load().map((r) => r.id));
  return known.has(id);
}

function formatsOf(withoutImages: boolean): TextFormatOffer[] {
  return [
    { format: 'epub', label: withoutImages ? 'EPUB without images' : 'EPUB with images' },
    { format: 'mobi', label: 'Kindle (MOBI)' },
    { format: 'txt', label: 'Plain text' },
  ];
}

function offsetOf(token: string | null): number {
  if (token === null || !/^[0-9]{1,9}$/.test(token)) return 0;
  return Number(token);
}

export interface SearchOptions {
  readonly text: string;
  readonly author?: string;
  /** A BCP 47 tag from the query, else the language setting (`any` or empty means no restriction). */
  readonly language: string;
  readonly withoutImages: boolean;
  readonly page: string | null;
}

export function searchIndex(o: SearchOptions): TextSearchPage {
  const textTokens = tokensOf(o.text);
  const authorTokens = tokensOf(o.author ?? '');
  if (textTokens.length === 0 && authorTokens.length === 0) return { items: [] };
  const lang = o.language.split('-')[0].toLowerCase();
  const restrict = lang !== '' && lang !== 'any';
  const whole = textTokens.join(' ');
  const prefixed: Row[] = [];
  const others: Row[] = [];
  const all = load();
  // Scan with the longest text token (or author token) over the joined keys; verify the rest on the row.
  const lead = [...textTokens, ...authorTokens].reduce((x, y) => (y.length > x.length ? y : x));
  let from = 0;
  while (from < all.length) {
    const pos = big.indexOf(lead, starts[from]);
    if (pos < 0) break;
    let lo = from;
    let hi = all.length - 1;
    while (lo < hi) {
      const mid = (lo + hi + 1) >> 1;
      if (starts[mid] <= pos) lo = mid;
      else hi = mid - 1;
    }
    from = lo + 1;
    const row = all[lo];
    if (restrict && row.language !== lang) continue;
    let ok = true;
    for (const t of textTokens) if (!row.k.includes(t)) { ok = false; break; }
    if (!ok) continue;
    for (const t of authorTokens) if (!row.a.includes(t)) { ok = false; break; }
    if (!ok) continue;
    (whole !== '' && row.t.startsWith(whole) ? prefixed : others).push(row);
  }
  const start = offsetOf(o.page);
  const total = prefixed.length + others.length;
  const items: TextItem[] = [];
  const offers = formatsOf(o.withoutImages);
  for (let i = start; i < Math.min(total, start + PAGE_SIZE); i++) {
    const row = i < prefixed.length ? prefixed[i] : others[i - prefixed.length];
    items.push({ id: row.id, title: row.title, authors: row.authors, language: row.language, formats: offers });
  }
  const end = start + PAGE_SIZE;
  return end < total ? { items, nextPage: String(end) } : { items };
}
