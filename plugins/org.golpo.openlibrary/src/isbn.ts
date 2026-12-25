// ISBN handling for the Open Library lookup (REF-303): checksum validation of ISBN-10 and ISBN-13, and the
// edition lookup by ISBN.
import type { MetadataCandidate, MetadataQuery } from '@golpoaudio/plugin-sdk/entry-points';
import { Client } from './client.js';
import { editionFields } from './fields.js';

/** The JSON object in `body`, or `undefined` when it is not JSON or not an object. */
export function parseObject(body: string): Record<string, unknown> | undefined {
  try {
    const value: unknown = JSON.parse(body);
    return typeof value === 'object' && value !== null && !Array.isArray(value) ? (value as Record<string, unknown>) : undefined;
  } catch {
    return undefined;
  }
}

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
export async function lookupByIsbn(query: MetadataQuery, client: Client): Promise<MetadataCandidate | undefined> {
  const isbn = normalizeIsbn(query.isbn);
  if (isbn === undefined) return undefined;
  const res = await client.get(`https://openlibrary.org/isbn/${isbn}.json`, (a) => a.status === 200 && parseObject(a.body) !== undefined);
  if (res.status === 404) return undefined;
  // Any other non-200 answer (4xx) and a body that is not a JSON object are failures of the service, not a miss.
  if (res.status !== 200) throw new host.PluginError('network', `Open Library answered ${res.status}`);
  const edition = parseObject(res.body);
  if (edition === undefined) throw new host.PluginError('network', 'Open Library sent an edition that is not a JSON object (bad response)');
  const { key, title, works } = edition;
  if (typeof title !== 'string' || title === '') return undefined;
  const id = typeof key === 'string' && key !== '' ? key.replace(/^\/books\//, '') : isbn;
  const work = await readWork(works, client);
  return { id, title, authors: [...query.authors], availability: 'free', confidence: 1, ...editionFields(edition, work, isbn) };
}

/**
 * The edition's work record, which carries the description. This is the second and last request of a lookup (the
 * spec allows 2), so it is never retried; any failure (rate limit, server error, offline, bad body) leaves the candidate without a
 * description, and the client keeps such an answer out of the cache.
 */
async function readWork(works: unknown, client: Client): Promise<Record<string, unknown> | undefined> {
  const key = Array.isArray(works) ? (works[0] as { key?: unknown } | undefined)?.key : undefined;
  if (typeof key !== 'string' || !/^\/works\/OL\w+W$/.test(key)) return undefined;
  try {
    const res = await client.get(`https://openlibrary.org${key}.json`, (a) => a.status === 200 && parseObject(a.body) !== undefined);
    return res.status === 200 ? parseObject(res.body) : undefined;
  } catch {
    return undefined;
  }
}
