// ISBN handling for the Open Library lookup (REF-303): checksum validation of ISBN-10 and ISBN-13, and the
// edition lookup by ISBN.
import type { MetadataCandidate, MetadataQuery } from '@golpo/plugin-sdk/entry-points';
import { editionFields } from './fields.js';

/** The ISBN as bare digits (a final X kept, in upper case), or `undefined` when it is not an ISBN with a correct check digit. */
export function normalizeIsbn(text: string | undefined): string | undefined {
  if (text === undefined) return undefined;
  const s = text.replace(/[-\s]/g, '').toUpperCase();
  if (/^\d{13}$/.test(s)) {
    let sum = 0;
    for (let i = 0; i < 13; i++) sum += Number(s[i]) * (i % 2 === 0 ? 1 : 3);
    return sum % 10 === 0 ? s : undefined;
  }
  if (/^\d{9}[\dX]$/.test(s)) {
    let sum = 0;
    for (let i = 0; i < 10; i++) sum += (s[i] === 'X' ? 10 : Number(s[i])) * (10 - i);
    return sum % 11 === 0 ? s : undefined;
  }
  return undefined;
}

/**
 * The edition of a valid ISBN as a candidate with confidence 1, or `undefined` when the input has no valid ISBN
 * or Open Library has no such edition (the caller then falls back to the text lookup). Open Library's edition
 * names its authors by key only, so the names come from the query.
 */
export async function lookupByIsbn(query: MetadataQuery): Promise<MetadataCandidate | undefined> {
  const isbn = normalizeIsbn(query.isbn);
  if (isbn === undefined) return undefined;
  const res = await host.fetch(`https://openlibrary.org/isbn/${isbn}.json`, { responseType: 'text' });
  if (res.status === 404) return undefined;
  // Mapping the other failures (rate limit, server error, offline) belongs to REF-306.
  if (res.status !== 200) throw new host.PluginError('network', `Open Library answered ${res.status}`);
  let edition: unknown;
  try {
    edition = JSON.parse(res.body);
  } catch {
    return undefined;
  }
  if (typeof edition !== 'object' || edition === null) return undefined;
  const { key, title, works } = edition as { key?: unknown; title?: unknown; works?: unknown };
  if (typeof title !== 'string' || title === '') return undefined;
  const id = typeof key === 'string' && key !== '' ? key.replace(/^\/books\//, '') : isbn;
  const work = await readWork(works);
  return { id, title, authors: [...query.authors], availability: 'free', confidence: 1, ...editionFields(edition as Record<string, unknown>, work, isbn) };
}

/**
 * The edition's work record, which carries the description. This is the second and last request of a lookup (the
 * spec allows 2), so it is never retried; any failure leaves the candidate without a description.
 */
async function readWork(works: unknown): Promise<Record<string, unknown> | undefined> {
  const key = Array.isArray(works) ? (works[0] as { key?: unknown } | undefined)?.key : undefined;
  if (typeof key !== 'string' || !/^\/works\/OL\w+W$/.test(key)) return undefined;
  try {
    const res = await host.fetch(`https://openlibrary.org${key}.json`, { responseType: 'text' });
    if (res.status !== 200) return undefined;
    const work: unknown = JSON.parse(res.body);
    return typeof work === 'object' && work !== null ? (work as Record<string, unknown>) : undefined;
  } catch {
    return undefined;
  }
}
