// `getDetails`: one catalogue record as the host's details. Sections become chapters, readers become narrators and
// the description is plain text that ends with the public-domain attribution line. `sizeBytes` is left out on
// purpose: the total size is known only from the archive's file metadata, which `getDownload` reads (REF-207), and a
// size must never be invented. Its sizes are per file there.
import type { BookDetails, Chapter } from '@golpoaudio/plugin-sdk/contracts';
import type { ItemId } from '@golpoaudio/plugin-sdk/entry-points';
import { type Answer, Client } from './client.js';
import { isUnfinished, NOT_FINISHED, toItem } from './records.js';
import { clip, plainParagraphs, plainText } from './text.js';

const FEED = 'https://librivox.org/api/feed/audiobooks?format=json&extended=1';
export const MAX_CHAPTERS = 1000;
const MAX_CHAPTER_TITLE = 300;
const MAX_CHAPTER_SECONDS = 31_536_000;
const MAX_DESCRIPTION = 10_000;
const PAGE_LINK = /^https:\/\/librivox\.org\/[^\s"'<>]{1,500}$/;
const SITE = 'https://librivox.org/';

export type Json = Record<string, unknown>;
export const isObject = (value: unknown): value is Json => typeof value === 'object' && value !== null && !Array.isArray(value);

export const notFound = () => new host.PluginError('not-entitled', 'the catalogue has no such recording', { reason: 'not-found' });

/** The catalogue names languages in English; the host wants a BCP 47 tag. Unknown names give no language. */
const LANGUAGES: Record<string, string> = {
  english: 'en',
  german: 'de',
  french: 'fr',
  spanish: 'es',
  italian: 'it',
  dutch: 'nl',
  portuguese: 'pt',
  russian: 'ru',
  latin: 'la',
  polish: 'pl',
  swedish: 'sv',
  danish: 'da',
  finnish: 'fi',
  chinese: 'zh',
  japanese: 'ja',
  greek: 'el',
  hebrew: 'he',
  hungarian: 'hu',
  czech: 'cs',
  bengali: 'bn',
  hindi: 'hi',
  esperanto: 'eo',
};

function languageTag(value: unknown): string | undefined {
  return typeof value === 'string' ? LANGUAGES[plainText(value).toLowerCase()] : undefined;
}

function wholeSeconds(value: unknown): number | undefined {
  const n = typeof value === 'string' && /^\s*\d+\s*$/.test(value) ? Number(value) : value;
  return typeof n === 'number' && Number.isSafeInteger(n) && n >= 0 && n <= MAX_CHAPTER_SECONDS ? n : undefined;
}

/** What a feed answer holds for one id: the record, or `undefined` for the catalogue's "not found" (404 or no books). */
export function readRecord(answer: Answer, id: string): Json | undefined | 'bad' {
  let body: unknown;
  try {
    body = JSON.parse(answer.body);
  } catch {
    return 'bad';
  }
  if (!isObject(body)) return 'bad';
  if (Array.isArray(body['books'])) return body['books'].find((b): b is Json => isObject(b) && String(b['id']) === id);
  return typeof body['error'] === 'string' ? undefined : 'bad';
}

/** The sections in section order (a section without a number goes last, ties keep the catalogue order). */
export function orderedSections(sections: unknown): Json[] | undefined {
  if (!Array.isArray(sections) || sections.length === 0) return undefined;
  const rows = sections.filter(isObject).map((section, index) => {
    const number = wholeSeconds(section['section_number']);
    return { section, index, number: number ?? Number.MAX_SAFE_INTEGER };
  });
  rows.sort((a, b) => a.number - b.number || a.index - b.index);
  if (rows.length > MAX_CHAPTERS) host.log.warn(`a recording has ${rows.length} sections; only the first ${MAX_CHAPTERS} are listed`);
  return rows.slice(0, MAX_CHAPTERS).map((row) => row.section);
}

/** One chapter per section, in section order; a section with no title is named by its number. */
export function chaptersOf(sections: unknown): Chapter[] | undefined {
  return orderedSections(sections)?.map((section, i) => {
    const raw = section['title'];
    const title = typeof raw === 'string' ? plainText(raw) : '';
    const chapter: Chapter = { title: clip(title === '' ? `Section ${i + 1}` : title, MAX_CHAPTER_TITLE) };
    const seconds = wholeSeconds(section['playtime']);
    if (seconds !== undefined) chapter.durationSeconds = seconds;
    return chapter;
  });
}

/** The last line of the description: public domain, volunteers, the readers and the LibriVox page. */
function attribution(narrators: readonly string[], link: string): string {
  const readers = narrators.length > 0 ? `read by LibriVox volunteers ${narrators.join(', ')}` : 'read by LibriVox volunteers';
  return `This recording is in the public domain, ${readers}. LibriVox page: ${link}`;
}

export async function getDetails(id: ItemId): Promise<BookDetails> {
  // The id goes into a URL: only a catalogue-shaped one does (a stored id from another source is simply unknown).
  if (!/^[1-9][0-9]{0,15}$/.test(id)) throw notFound();

  const client = new Client(); // one per call: the request cap counts per call
  const answer = await client.get(`${FEED}&id=${id}`, (a) => readRecord(a, id) !== 'bad');
  const record = readRecord(answer, id);
  if (record === 'bad') throw new host.PluginError('network', `the catalogue answer (status ${answer.status}) is not a recording`);
  if (record === undefined) throw notFound();

  const item = toItem(record);
  if (item !== undefined && isUnfinished(record)) throw new host.PluginError('not-entitled', NOT_FINISHED, { reason: 'not-found' });
  if (item === undefined) throw new host.PluginError('network', 'the catalogue record has no usable id or title');

  const details: BookDetails = { ...item, id, acquireMethods: ['free'] };
  const language = languageTag(record['language']);
  if (language !== undefined) details.language = language;
  const year = record['copyright_year'];
  if (typeof year === 'string' && /^[1-9][0-9]{3}$/.test(year.trim())) details.releaseDate = year.trim();

  const chapters = chaptersOf(record['sections']);
  if (chapters !== undefined) details.chapters = chapters;
  if (details.durationSeconds === undefined && chapters !== undefined) {
    const sum = chapters.reduce((total, c) => total + (c.durationSeconds ?? 0), 0);
    if (sum > 0 && sum <= MAX_CHAPTER_SECONDS) details.durationSeconds = sum;
  }

  const rawLink = typeof record['url_librivox'] === 'string' ? record['url_librivox'].trim() : '';
  const line = attribution(details.narrators ?? [], PAGE_LINK.test(rawLink) ? rawLink : SITE);
  const text = typeof record['description'] === 'string' ? plainParagraphs(record['description']) : '';
  const room = MAX_DESCRIPTION - Array.from(line).length - 2;
  details.description = text === '' ? line : `${clip(text, Math.max(room, 1))}\n\n${line}`;
  return details;
}
