// How sure a record is the book of the query: identifiers, and the similarity of title and author.
import type { MetadataQuery } from '@golpoaudio/plugin-sdk/entry-points';
import { isbn13 } from './isbn.js';
import { namesLanguage, type BookRecord } from './record.js';

/** Only an identifier gives 1: a perfect match of title and author gives this. */
export const MAX_TEXT_CONFIDENCE = 0.95;
/** What a title is worth that matches only without its edition note. */
const WITHOUT_NOTE = 0.95;
/** Longest text compared: the comparison takes time with the product of both lengths, and a call has 2 s of CPU. */
const MAX_COMPARED = 200;

/** Lower case, accents and punctuation removed, white space collapsed. Letters and digits of any script are kept. */
export function normalizeText(text: string): string {
  return text
    .normalize('NFKD')
    .replace(/\p{M}/gu, '')
    .toLowerCase()
    .replace(/[^\p{L}\p{N}]+/gu, ' ')
    .trim();
}

function distance(x: readonly string[], y: readonly string[]): number {
  let prev = Array.from({ length: y.length + 1 }, (_, j) => j);
  for (let i = 1; i <= x.length; i += 1) {
    const row = [i];
    for (let j = 1; j <= y.length; j += 1) {
      row.push(Math.min(prev[j]! + 1, row[j - 1]! + 1, prev[j - 1]! + (x[i - 1] === y[j - 1] ? 0 : 1)));
    }
    prev = row;
  }
  return prev[y.length]!;
}

/** 1 minus the edit distance divided by the longer length, after normalisation; 1 means equal. */
export function similarity(a: string, b: string): number {
  const x = normalizeText(a);
  const y = normalizeText(b);
  if (x === y) return 1;
  const p = Array.from(x).slice(0, MAX_COMPARED);
  const q = Array.from(y).slice(0, MAX_COMPARED);
  const longest = Math.max(p.length, q.length);
  // A cut text is never equal to another one, only close to it.
  return Math.min(0.99, 1 - distance(p, q) / longest);
}

/**
 * The title without a note about the edition at its end: "Dracula (Unabridged)", "The Time Machine (AmazonClassics
 * Edition)". A note that names a language stays, because a translation is another book.
 */
export function withoutEditionNote(title: string): string {
  const note = /\s*[([]([^()[\]]*)[)\]]\s*$/.exec(title);
  if (note === null || note.index === 0) return title;
  const text = normalizeText(note[1]!);
  return /\b(edition|unabridged|audiobook)\b/.test(text) && !namesLanguage(text) ? title.slice(0, note.index) : title;
}

function titleSimilarity(wanted: string, record: BookRecord): number {
  let best = similarity(wanted, record.title);
  if (best < 1 && record.subtitle !== undefined) best = Math.max(best, similarity(wanted, `${record.title} ${record.subtitle}`));
  if (best < WITHOUT_NOTE) {
    const [a, b] = [withoutEditionNote(wanted), withoutEditionNote(record.title)];
    if (a !== wanted || b !== record.title) best = Math.max(best, WITHOUT_NOTE * similarity(a, b));
  }
  return best;
}

/**
 * 1 when the record carries the ISBN or the ASIN of the query. Otherwise 0.95 times (0.7 * title similarity +
 * 0.3 * author agreement); the agreement is the best similarity of the first queried author to any author of the
 * record, and 0 without a queried author. The position in the answer plays no part.
 */
export function confidence(query: MetadataQuery, record: BookRecord): number {
  const isbn = isbn13(query.isbn);
  if (isbn !== undefined && isbn === record.isbn) return 1;
  if (query.asin !== undefined && query.asin.toUpperCase() === record.id) return 1;
  const author = query.authors[0];
  const agreement = author === undefined ? 0 : Math.max(0, ...record.authors.map((a) => similarity(author, a)));
  return MAX_TEXT_CONFIDENCE * (0.7 * titleSimilarity(query.title, record) + 0.3 * agreement);
}
