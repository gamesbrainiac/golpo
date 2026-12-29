// One book of an Audnexus answer, cut down to what the plugin uses. Ratings, ASINs of people, genres and everything
// else of the answer are dropped here, before anything is cached. A field without a usable value is left out.
import type { MetadataCandidate } from '@golpoaudio/plugin-sdk/plugin';
import { isbn13 } from './isbn.js';
import { plainText } from './plain-text.js';

/** The optional fields of a candidate that Audnexus can fill. */
export type Details = Partial<
  Pick<MetadataCandidate, 'narrators' | 'durationSeconds' | 'coverUrl' | 'description' | 'publisher' | 'releaseDate' | 'language' | 'series'>
>;

export interface BookRecord {
  id: string;
  title: string;
  subtitle?: string;
  authors: string[];
  /** ISBN-13 with a correct check digit. It only raises the confidence: a candidate has no field for it. */
  isbn?: string;
  /** Neither abridged nor a dramatisation. */
  unabridged: boolean;
  details: Details;
}

const MAX_TITLE = 300;
const MAX_NAME = 200;
const MAX_PEOPLE = 20;
const MAX_DESCRIPTION = 10000;
const MAX_DURATION_SECONDS = 31_536_000;
const MAX_POSITION = 100_000;

/** Audible's names of languages as BCP 47 tags. */
const LANGUAGES: ReadonlyMap<string, string> = new Map(Object.entries({
  afrikaans: 'af', arabic: 'ar', basque: 'eu', bengali: 'bn', bulgarian: 'bg', catalan: 'ca', croatian: 'hr', czech: 'cs',
  danish: 'da', dutch: 'nl', english: 'en', estonian: 'et', finnish: 'fi', french: 'fr', galician: 'gl', german: 'de',
  greek: 'el', gujarati: 'gu', hebrew: 'he', hindi: 'hi', hungarian: 'hu', icelandic: 'is', indonesian: 'id', irish: 'ga',
  italian: 'it', japanese: 'ja', kannada: 'kn', korean: 'ko', latin: 'la', latvian: 'lv', lithuanian: 'lt',
  malayalam: 'ml', mandarin_chinese: 'zh', chinese: 'zh', marathi: 'mr', norwegian: 'no', persian: 'fa', polish: 'pl',
  portuguese: 'pt', punjabi: 'pa', romanian: 'ro', russian: 'ru', serbian: 'sr', slovak: 'sk', slovene: 'sl',
  slovenian: 'sl', spanish: 'es', swedish: 'sv', tamil: 'ta', telugu: 'te', thai: 'th', turkish: 'tr', ukrainian: 'uk',
  urdu: 'ur', vietnamese: 'vi', welsh: 'cy',
}));

const isObject = (value: unknown): value is Record<string, unknown> => typeof value === 'object' && value !== null && !Array.isArray(value);

/** Whether a normalised text has the name of a language as one of its words. */
export const namesLanguage = (text: string): boolean => text.split(' ').some((word) => LANGUAGES.has(word));

function text(raw: unknown, max: number): string | undefined {
  if (typeof raw !== 'string') return undefined;
  const cut = Array.from(raw.replace(/\s+/g, ' ').trim()).slice(0, max).join('').trim();
  return cut === '' ? undefined : cut;
}

/**
 * The names of a list of people. The service writes a role behind a name ("Ang Lee - introduction", "A. Person —
 * Other"). With `dropRoles` such people are left out, unless nobody else is there; otherwise only the role is cut.
 */
function names(raw: unknown, dropRoles: boolean): string[] {
  if (!Array.isArray(raw)) return [];
  const all: { name: string; role: boolean }[] = [];
  for (const person of raw) {
    const full = text(isObject(person) ? person['name'] : undefined, MAX_NAME);
    if (full === undefined) continue;
    const name = full.replace(/\s[-–—]\s.*$/, '');
    if (!all.some((p) => p.name === name)) all.push({ name, role: name !== full });
  }
  const main = all.filter((p) => !p.role);
  return (dropRoles && main.length > 0 ? main : all).slice(0, MAX_PEOPLE).map((p) => p.name);
}

export function languageTag(raw: unknown): string | undefined {
  return typeof raw === 'string' ? LANGUAGES.get(raw.trim().toLowerCase().replace(/\s+/g, '_')) : undefined;
}

/** The day of a time stamp. Years after 2100 are the shop's way to say that there is no date. */
export function releaseDate(raw: unknown): string | undefined {
  const day = typeof raw === 'string' ? /^(\d{4})-(\d{2})-(\d{2})(?:T|$)/.exec(raw) : null;
  if (day === null || Number(day[1]) < 1000 || Number(day[1]) > 2100 || Number.isNaN(Date.parse(day[0].slice(0, 10)))) return undefined;
  return day[0].slice(0, 10);
}

/** The address of the cover, only on the one picture host of the manifest. The plugin never requests it. */
export function coverUrl(raw: unknown): string | undefined {
  return typeof raw === 'string' && raw.length <= 2048 && /^https:\/\/m\.media-amazon\.com\/[!-~]+$/.test(raw) ? raw : undefined;
}

/** The series. A position that is no single number ("1-3") is left out. */
export function series(raw: unknown): Details['series'] {
  if (!isObject(raw)) return undefined;
  const name = text(raw['name'], MAX_NAME);
  if (name === undefined) return undefined;
  const given = typeof raw['position'] === 'number' ? String(raw['position']) : raw['position'];
  const position = typeof given === 'string' && /^\d{1,6}(\.\d{1,3})?$/.test(given.trim()) ? Number(given) : undefined;
  return position === undefined || position > MAX_POSITION ? { name } : { name, position };
}

export function durationSeconds(raw: unknown): number | undefined {
  // 0 minutes stands for a book that is not out yet.
  if (typeof raw !== 'number' || !Number.isFinite(raw) || raw <= 0) return undefined;
  const seconds = Math.round(raw * 60);
  return seconds > 0 && seconds <= MAX_DURATION_SECONDS ? seconds : undefined;
}

/** A record of the answer, or `undefined` when it has no id or no title. */
export function readRecord(raw: unknown): BookRecord | undefined {
  if (!isObject(raw)) return undefined;
  const { asin, subtitle, isbn } = raw;
  const title = text(raw['title'], MAX_TITLE);
  if (typeof asin !== 'string' || !/^[A-Za-z0-9]{10}$/.test(asin) || title === undefined) return undefined;
  const narrators = names(raw['narrators'], false);
  const details = {
    narrators: narrators.length === 0 ? undefined : narrators,
    durationSeconds: durationSeconds(raw['runtimeLengthMin']),
    coverUrl: coverUrl(raw['image']),
    // `summary` is the whole text, as HTML; `description` is its beginning.
    description: plainText(raw['summary'], MAX_DESCRIPTION) ?? plainText(raw['description'], MAX_DESCRIPTION),
    publisher: text(raw['publisherName'], MAX_NAME),
    releaseDate: releaseDate(raw['releaseDate']),
    language: languageTag(raw['language']),
    series: series(raw['seriesPrimary']),
  };
  const sub = text(subtitle, MAX_TITLE);
  const checked = isbn13(typeof isbn === 'string' ? isbn : undefined);
  return {
    id: asin.toUpperCase(),
    title,
    ...(sub === undefined ? {} : { subtitle: sub }),
    authors: names(raw['authors'], true),
    ...(checked === undefined ? {} : { isbn: checked }),
    unabridged: raw['formatType'] === 'unabridged',
    details: Object.fromEntries(Object.entries(details).filter(([, v]) => v !== undefined)) as Details,
  };
}

/** The records of an answer without repeated ids, or `undefined` when the body is not a JSON list. */
export function readAnswer(body: string): BookRecord[] | undefined {
  let list: unknown;
  try {
    list = JSON.parse(body);
  } catch {
    return undefined;
  }
  if (!Array.isArray(list)) return undefined;
  const byId = new Map<string, BookRecord>();
  for (const raw of list) {
    const record = readRecord(raw);
    if (record !== undefined && !byId.has(record.id)) byId.set(record.id, record);
  }
  return [...byId.values()];
}
