// Maps one LibriVox audiobook record to the host's search item. The catalogue is irregular (numbers as strings,
// HTML in text, fields missing), so every field is read defensively and a record that cannot make an item
// gives `undefined`: the caller drops it and keeps the rest.
import type { BookItem } from '@golpoaudio/plugin-sdk/contracts';
import { clip, plainText } from './text.js';

const MAX_TITLE = 300;
const MAX_PEOPLE = 20;
const MAX_DURATION_SECONDS = 31_536_000;

export const NOT_FINISHED = 'This recording is not finished on LibriVox yet';
const IDENTIFIER = /^[A-Za-z0-9][A-Za-z0-9._-]{0,99}$/;

type Json = Record<string, unknown>;

const isObject = (value: unknown): value is Json => typeof value === 'object' && value !== null && !Array.isArray(value);

function text(value: unknown): string {
  return typeof value === 'string' ? plainText(value) : '';
}

/** A whole number given as a number or a numeric string, else `undefined`. */
function wholeNumber(value: unknown): number | undefined {
  const n = typeof value === 'string' && /^\s*\d+\s*$/.test(value) ? Number(value) : value;
  return typeof n === 'number' && Number.isSafeInteger(n) && n >= 0 ? n : undefined;
}

function unique(names: string[]): string[] {
  return names.filter((name, i) => name !== '' && names.indexOf(name) === i).slice(0, MAX_PEOPLE);
}

function authorNames(value: unknown): string[] {
  if (!Array.isArray(value)) return [];
  return unique(value.map((a) => (isObject(a) ? [text(a['first_name']), text(a['last_name'])].filter(Boolean).join(' ') : '')));
}

/** Readers of the sections (present on a full record; the trimmed fixtures have none). */
function readerNames(sections: unknown): string[] {
  if (!Array.isArray(sections)) return [];
  return unique(
    sections.flatMap((s) =>
      isObject(s) && Array.isArray(s['readers']) ? s['readers'].map((r) => (isObject(r) ? text(r['display_name']) : '')) : [],
    ),
  );
}

/**
 * The format tag of a recording, only when the record itself names an MP3 file for every section (`listen_url`): the
 * same files `getDownload` hands out. A record without sections, or with one file unnamed or in another format, gets no
 * tag. Nothing is requested to find out, so an archive.org search result (no file names) has none either.
 */
function formatTags(sections: unknown): string[] | undefined {
  if (!Array.isArray(sections) || sections.length === 0) return undefined;
  const isMp3 = (s: unknown): boolean => isObject(s) && typeof s['listen_url'] === 'string' && /\.mp3$/i.test(s['listen_url'].trim().split(/[?#]/)[0] ?? '');
  return sections.every(isMp3) ? ['MP3'] : undefined;
}

/** The identifier is the last path part of `url_iarchive` (`https://archive.org/details/<identifier>`). */
export function identifierOf(record: unknown): string | undefined {
  const link = isObject(record) ? record['url_iarchive'] : undefined;
  if (typeof link !== 'string') return undefined;
  const last = (link.trim().split(/[?#]/)[0] ?? '').split('/').filter((part) => part !== '').pop();
  return last !== undefined && IDENTIFIER.test(last) ? last : undefined;
}

/**
 * True when the record SAYS it has no archive item: `url_iarchive` is present (empty, null or not a usable link).
 * A record without the key is not judged here (the field may simply be trimmed); `getDownload` still refuses it.
 */
export function isUnfinished(record: unknown): boolean {
  return isObject(record) && 'url_iarchive' in record && identifierOf(record) === undefined;
}

/** The search item for one record, or `undefined` when it has no usable id or title. */
export function toItem(record: unknown): BookItem | undefined {
  if (!isObject(record)) return undefined;
  const id = typeof record['id'] === 'number' ? String(record['id']) : text(record['id']);
  const title = text(record['title']);
  if (!/^[1-9][0-9]{0,15}$/.test(id) || title === '') return undefined;

  const item: BookItem = { id, title: clip(title, MAX_TITLE), authors: authorNames(record['authors']), availability: 'free' };
  const narrators = readerNames(record['sections']);
  if (narrators.length > 0) item.narrators = narrators;
  const seconds = wholeNumber(record['totaltimesecs']);
  if (seconds !== undefined && seconds <= MAX_DURATION_SECONDS) item.durationSeconds = seconds;
  const tags = formatTags(record['sections']);
  if (tags !== undefined) item.tags = tags;
  return item;
}
