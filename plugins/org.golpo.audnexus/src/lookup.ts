// The lookup: which searches are sent, and how the records become candidates.
//
// The service has no lookup by ISBN, and its API description does not say that `q` takes one, so the search is always
// by title and first author. A known ISBN or ASIN stays on the device and only raises the confidence of its record.
import type { MetadataCandidate, MetadataQuery } from '@golpoaudio/plugin-sdk/plugin';
import type { Client } from './client.js';
import { confidence, withoutEditionNote } from './match.js';
import type { BookRecord } from './record.js';

const MAX_CANDIDATES = 10;
const REGIONS = ['us', 'uk', 'au', 'ca', 'de', 'es', 'fr', 'in', 'it', 'jp'];

// `encodeURIComponent` leaves !'()* alone; the recorded requests encode everything but unreserved characters.
const enc = (s: string) => encodeURIComponent(s).replace(/[!'()*]/g, (c) => `%${c.charCodeAt(0).toString(16).toUpperCase()}`);

/** The at most two search texts: title and author, then a shorter one for when the first finds nothing. */
export function searchTexts(title: string, author: string | undefined): string[] {
  const clean = (s: string) => s.replace(/\s+/g, ' ').trim();
  const full = clean(title);
  const name = clean(author ?? '');
  // Without the edition note and the subtitle; if there is neither, without the author, whose name may be spelt otherwise.
  const short = clean(withoutEditionNote(full).split(/:\s/)[0]!) || full;
  const texts = [clean(`${full} ${name}`), short === full ? full : clean(`${short} ${name}`)];
  return [...new Set(texts)].filter((t) => t !== '');
}

/**
 * Best confidence first. Several editions of one title tie, and only the length can tell them apart, which the host
 * compares: so a record with a length comes before one without, and a whole reading before an adaptation or an
 * abridgement. The service's own order is only what is left after that.
 */
function rank(a: { c: number; r: BookRecord }, b: { c: number; r: BookRecord }): number {
  return (
    b.c - a.c ||
    Number(b.r.details.durationSeconds !== undefined) - Number(a.r.details.durationSeconds !== undefined) ||
    Number(b.r.unabridged) - Number(a.r.unabridged)
  );
}

export async function lookup(query: MetadataQuery, setting: unknown, client: Client): Promise<readonly MetadataCandidate[]> {
  const region = typeof setting === 'string' && REGIONS.includes(setting) ? setting : 'us';
  let records: readonly BookRecord[] = [];
  for (const text of searchTexts(query.title, query.authors[0])) {
    records = await client.search(`https://api.audnex.us/books/search?q=${enc(text)}&region=${region}`);
    if (records.length > 0) break;
  }
  return records
    .map((r) => ({ c: confidence(query, r), r }))
    .sort(rank)
    .slice(0, MAX_CANDIDATES)
    .map(({ c, r }) => ({ id: r.id, title: r.title, authors: r.authors, availability: 'free', confidence: c, ...r.details }));
}
