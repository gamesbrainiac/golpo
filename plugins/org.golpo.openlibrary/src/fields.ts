// Candidate fields of the Open Library plugin (REF-305), shared by the ISBN path and the text path: description
// (text or `{ type, value }`), publisher, release date, language, and the cover address. Absent fields are left
// out of the candidate (never `null`), as the host document allows. Open Library names no series in these
// records, so `series` is never set.
import type { MetadataCandidate } from '@golpoaudio/plugin-sdk/entry-points';

/** The optional candidate fields this module fills. */
export type CandidateFields = Partial<Pick<MetadataCandidate, 'description' | 'publisher' | 'releaseDate' | 'language' | 'coverUrl'>>;

const MAX_DESCRIPTION = 10000;
const MAX_PUBLISHER = 200;

/** ISO 639-2 codes (bibliographic and terminological forms) that Open Library uses, mapped to BCP 47 tags. */
const LANGUAGES: Readonly<Record<string, string>> = {
  eng: 'en', fre: 'fr', fra: 'fr', ger: 'de', deu: 'de', spa: 'es', ita: 'it', por: 'pt', dut: 'nl', nld: 'nl',
  rus: 'ru', chi: 'zh', zho: 'zh', jpn: 'ja', kor: 'ko', ara: 'ar', heb: 'he', hin: 'hi', ben: 'bn', urd: 'ur',
  pol: 'pl', swe: 'sv', dan: 'da', nor: 'no', fin: 'fi', gre: 'el', ell: 'el', tur: 'tr', lat: 'la', gle: 'ga',
  wel: 'cy', cym: 'cy', cze: 'cs', ces: 'cs', hun: 'hu', rum: 'ro', ron: 'ro', ukr: 'uk', per: 'fa', fas: 'fa',
  tha: 'th', vie: 'vi', ind: 'id', cat: 'ca', hrv: 'hr', srp: 'sr', bul: 'bg', slo: 'sk', slk: 'sk', slv: 'sl',
  lit: 'lt', lav: 'lv', est: 'et', ice: 'is', isl: 'is', afr: 'af', san: 'sa', tam: 'ta', tel: 'te', mar: 'mr',
};

const MONTHS = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'];

const nonEmpty = (v: unknown): v is string => typeof v === 'string' && v.trim() !== '';
const clip = (s: string, max: number) => Array.from(s).slice(0, max).join('');

/** A description given as text or as an object with a `value` field; `undefined` when it is neither or empty. */
export function descriptionText(raw: unknown): string | undefined {
  const text = typeof raw === 'object' && raw !== null ? (raw as { value?: unknown }).value : raw;
  return nonEmpty(text) ? clip(text.trim(), MAX_DESCRIPTION) : undefined;
}

/** The BCP 47 tag of an ISO 639-2 code (`eng`, or a `/languages/eng` key); `undefined` for an unknown code. */
export function languageTag(raw: unknown): string | undefined {
  const key = typeof raw === 'object' && raw !== null ? (raw as { key?: unknown }).key : raw;
  if (typeof key !== 'string') return undefined;
  return LANGUAGES[key.replace(/^\/languages\//, '').toLowerCase()];
}

/** `YYYY`, `YYYY-MM` or `YYYY-MM-DD` from a year number or an edition's free-form publish date; `undefined` if none is readable. */
export function releaseDate(raw: unknown): string | undefined {
  if (typeof raw === 'number') return Number.isInteger(raw) && raw >= 1000 && raw <= 2999 ? String(raw) : undefined;
  if (!nonEmpty(raw)) return undefined;
  const s = raw.trim();
  const iso = /^(\d{4})(?:-(\d{2})(?:-(\d{2}))?)?$/.exec(s);
  const named = /^([A-Za-z]{3})[A-Za-z]*\.?\s+(?:(\d{1,2}),?\s+)?(\d{4})$/.exec(s);
  let year: string | undefined;
  let month: string | undefined;
  let day: string | undefined;
  if (iso !== null) [, year, month, day] = iso;
  else if (named !== null) {
    const m = MONTHS.indexOf(named[1]!.toLowerCase());
    if (m >= 0) {
      year = named[3];
      month = String(m + 1).padStart(2, '0');
      day = named[2]?.padStart(2, '0');
    }
  }
  if (year === undefined) year = /(?<!\d)(\d{4})(?!\d)/.exec(s)?.[1];
  if (year === undefined || Number(year) < 1000 || Number(year) > 2999) return undefined;
  if (month !== undefined && (Number(month) < 1 || Number(month) > 12)) return year;
  if (month !== undefined && day !== undefined && (Number(day) < 1 || Number(day) > 31)) return `${year}-${month}`;
  return [year, month, day].filter((p) => p !== undefined).join('-');
}

/** The large cover of the first usable cover id (`-1` means none), else of the ISBN, else `undefined`. The plugin only builds the address. */
export function coverUrl(coverIds: unknown, isbn?: unknown): string | undefined {
  const ids = Array.isArray(coverIds) ? coverIds : [coverIds];
  const id = ids.find((c): c is number => typeof c === 'number' && Number.isSafeInteger(c) && c > 0);
  if (id !== undefined) return `https://covers.openlibrary.org/b/id/${id}-L.jpg`;
  if (typeof isbn === 'string' && /^(\d{13}|\d{9}[\dX])$/.test(isbn)) return `https://covers.openlibrary.org/b/isbn/${isbn}-L.jpg`;
  return undefined;
}

/** Drops the entries whose value is `undefined`, so absent fields stay absent. */
export function present(fields: Record<string, string | undefined>): CandidateFields {
  return Object.fromEntries(Object.entries(fields).filter(([, v]) => v !== undefined)) as CandidateFields;
}

/** Fields of one search document (title lookup). */
export function searchDocFields(doc: Record<string, unknown>): CandidateFields {
  const publishers = Array.isArray(doc.publisher) ? doc.publisher.filter(nonEmpty) : [];
  const languages = Array.isArray(doc.language) ? doc.language.map(languageTag).filter(nonEmpty) : [];
  const isbns = Array.isArray(doc.isbn) ? doc.isbn.filter((i): i is string => typeof i === 'string') : [];
  return present({
    publisher: publishers[0] === undefined ? undefined : clip(publishers[0].trim(), MAX_PUBLISHER),
    releaseDate: releaseDate(doc.first_publish_year),
    language: languages[0],
    coverUrl: coverUrl(doc.cover_i, isbns[0]),
  });
}

/** Fields of an edition (ISBN lookup) and, when it was readable, its work record (the description). */
export function editionFields(edition: Record<string, unknown>, work: Record<string, unknown> | undefined, isbn: string): CandidateFields {
  const publishers = Array.isArray(edition.publishers) ? edition.publishers.filter(nonEmpty) : [];
  const languages = Array.isArray(edition.languages) ? edition.languages.map(languageTag).filter(nonEmpty) : [];
  return present({
    description: descriptionText(work?.description) ?? descriptionText(edition.description),
    publisher: publishers[0] === undefined ? undefined : clip(publishers[0].trim(), MAX_PUBLISHER),
    releaseDate: releaseDate(edition.publish_date),
    language: languages[0],
    coverUrl: coverUrl(edition.covers, isbn),
  });
}
