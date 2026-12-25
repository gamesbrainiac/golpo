// Title and author lookup of the Open Library plugin (REF-304): the search request, the deterministic confidence
// (design D7), the ordering and the 10-candidate cap. Candidate fields beyond id, title and authors are in fields.ts (REF-305);
// requests, errors and the cache go through the client (REF-306).
import type { MetadataCandidate, MetadataQuery } from '@golpoaudio/plugin-sdk/entry-points';
import { Client } from './client.js';
import { searchDocFields } from './fields.js';

const MAX_CANDIDATES = 10;
/** Only an ISBN match reaches 1, so a text match is clamped below it. */
const MAX_TEXT_CONFIDENCE = 0.95;
const SEARCH_FIELDS = 'key,title,author_name,first_publish_year,cover_i,language,publisher,isbn';

/** Lower case, punctuation removed, white space collapsed. Letters and digits of any script are kept. */
export function normalizeText(text: string): string {
  return text
    .normalize('NFKD')
    .replace(/\p{M}/gu, '')
    .toLowerCase()
    .replace(/[^\p{L}\p{N}]+/gu, ' ')
    .trim();
}

function levenshtein(a: string, b: string): number {
  const x = Array.from(a);
  const y = Array.from(b);
  let prev = Array.from({ length: y.length + 1 }, (_, j) => j);
  for (let i = 1; i <= x.length; i++) {
    const row = [i];
    for (let j = 1; j <= y.length; j++) {
      row.push(Math.min(prev[j]! + 1, row[j - 1]! + 1, prev[j - 1]! + (x[i - 1] === y[j - 1] ? 0 : 1)));
    }
    prev = row;
  }
  return prev[y.length]!;
}

/** Normalised Levenshtein ratio in 0..1 of two texts after normalisation; 1 means equal. Two empty texts are equal. */
export function similarity(a: string, b: string): number {
  const x = normalizeText(a);
  const y = normalizeText(b);
  const longest = Math.max(Array.from(x).length, Array.from(y).length);
  return longest === 0 ? 1 : 1 - levenshtein(x, y) / longest;
}

/**
 * `0.7 * titleSimilarity + 0.3 * authorAgreement`, clamped to 0.95. Author agreement is the best similarity of
 * the first queried author to any author of the record; with no queried author there is no evidence and it is 0.
 */
export function textConfidence(query: MetadataQuery, title: string, authors: readonly string[]): number {
  const wanted = query.authors[0];
  const agreement = wanted === undefined ? 0 : Math.max(0, ...authors.map((a) => similarity(wanted, a)));
  return Math.min(MAX_TEXT_CONFIDENCE, 0.7 * similarity(query.title, title) + 0.3 * agreement);
}

// `encodeURIComponent` leaves !'()* alone; the recorded requests encode everything but unreserved characters.
const enc = (s: string) => encodeURIComponent(s).replace(/[!'()*]/g, (c) => `%${c.charCodeAt(0).toString(16).toUpperCase()}`);

/** The search request: only the title and the first author leave the device (never an ISBN or other query data). */
function searchUrl(query: MetadataQuery): string {
  const author = query.authors[0];
  const authorPart = author === undefined || author === '' ? '' : `&author=${enc(author)}`;
  return `https://openlibrary.org/search.json?title=${enc(query.title)}${authorPart}&limit=${MAX_CANDIDATES}&fields=${SEARCH_FIELDS}`;
}

/** The `docs` array of a search answer, or `undefined` when the body is not JSON or has no such array. */
function searchDocs(body: string): unknown[] | undefined {
  try {
    const docs = (JSON.parse(body) as { docs?: unknown } | null)?.docs;
    return Array.isArray(docs) ? docs : undefined;
  } catch {
    return undefined;
  }
}

/** The title and author lookup: the hand-over point of the ISBN path. At most 10 candidates, best first. */
export async function lookupByText(query: MetadataQuery, client: Client): Promise<readonly MetadataCandidate[]> {
  const res = await client.get(searchUrl(query), (a) => a.status === 200 && searchDocs(a.body) !== undefined);
  if (res.status !== 200) throw new host.PluginError('network', `Open Library answered ${res.status}`);
  const docs = searchDocs(res.body);
  if (docs === undefined) throw new host.PluginError('network', 'Open Library sent a search answer that is not a result list (bad response)');
  const seen = new Set<string>();
  const found: MetadataCandidate[] = [];
  for (const doc of docs as Record<string, unknown>[]) {
    if (typeof doc !== 'object' || doc === null) continue;
    const { key, title, author_name: names } = doc;
    if (typeof key !== 'string' || typeof title !== 'string' || title === '') continue;
    const id = key.replace(/^\/works\//, '');
    if (id === '' || seen.has(id)) continue;
    seen.add(id);
    const authors = Array.isArray(names) ? names.filter((n): n is string => typeof n === 'string') : [];
    found.push({ id, title, authors, availability: 'free', confidence: textConfidence(query, title, authors), ...searchDocFields(doc) });
  }
  // Array sort is stable: equal confidence keeps Open Library's own order, so the same response gives the same list.
  return found.sort((a, b) => b.confidence - a.confidence).slice(0, MAX_CANDIDATES);
}
