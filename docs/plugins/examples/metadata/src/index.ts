// The worked example of the metadata guide: a metadata plugin for a sample catalogue, modelled on the Open Library
// plugin. It makes at most 2 requests per call and keeps answers for 24 hours.
import { definePlugin } from '@golpoaudio/plugin-sdk';
import type { MetadataCandidate } from '@golpoaudio/plugin-sdk';
import type { MetadataQuery } from '@golpoaudio/plugin-sdk/entry-points';

const BASE_URL = 'https://catalogue.example.org';
const COVER_URL = 'https://covers.example.org';
const MAX_REQUESTS = 2;
const MAX_CANDIDATES = 10;
const MAX_TEXT_CONFIDENCE = 0.95;
const CACHE_TTL_MS = 24 * 60 * 60 * 1000;
const MAX_ENTRY_CHARS = 64 * 1024;

// ---- ISBN ----------------------------------------------------------------------------------------------------

/** The ISBN as bare digits, or `undefined` when it is not an ISBN-10 or ISBN-13 with a correct check digit. */
function normalizeIsbn(text: string | undefined): string | undefined {
  const s = (text ?? '').replace(/[-\s]/g, '').toUpperCase();
  let sum = 0;
  if (/^\d{13}$/.test(s)) {
    for (let i = 0; i < 13; i++) sum += Number(s[i]) * (i % 2 === 0 ? 1 : 3);
    return sum % 10 === 0 ? s : undefined;
  }
  if (/^\d{9}[\dX]$/.test(s)) {
    for (let i = 0; i < 10; i++) sum += (s[i] === 'X' ? 10 : Number(s[i])) * (10 - i);
    return sum % 11 === 0 ? s : undefined;
  }
  return undefined;
}

// ---- Confidence ----------------------------------------------------------------------------------------------

const normalizeText = (text: string): string =>
  text.normalize('NFKD').replace(/\p{M}/gu, '').toLowerCase().replace(/[^\p{L}\p{N}]+/gu, ' ').trim();

function distance(a: string, b: string): number {
  const x = Array.from(a);
  const y = Array.from(b);
  let prev = Array.from({ length: y.length + 1 }, (_, j) => j);
  for (let i = 1; i <= x.length; i++) {
    const row = [i];
    for (let j = 1; j <= y.length; j++) row.push(Math.min(prev[j]! + 1, row[j - 1]! + 1, prev[j - 1]! + (x[i - 1] === y[j - 1] ? 0 : 1)));
    prev = row;
  }
  return prev[y.length]!;
}

/** From 0 to 1; 1 means the two texts are equal once case, accents and punctuation are ignored. */
function similarity(a: string, b: string): number {
  const x = normalizeText(a);
  const y = normalizeText(b);
  const longest = Math.max(Array.from(x).length, Array.from(y).length);
  return longest === 0 ? 1 : 1 - distance(x, y) / longest;
}

/** `0.7 * title similarity + 0.3 * author agreement`, never above 0.95. Without a queried author there is no agreement. */
function textConfidence(query: MetadataQuery, title: string, authors: readonly string[]): number {
  const wanted = query.authors[0];
  const agreement = wanted === undefined ? 0 : Math.max(0, ...authors.map((author) => similarity(wanted, author)));
  return Math.min(MAX_TEXT_CONFIDENCE, 0.7 * similarity(query.title, title) + 0.3 * agreement);
}

// ---- Fields --------------------------------------------------------------------------------------------------

const LANGUAGES: Readonly<Record<string, string>> = { eng: 'en', fre: 'fr', ger: 'de', spa: 'es', ita: 'it' };
type Fields = Partial<Pick<MetadataCandidate, 'description' | 'publisher' | 'releaseDate' | 'language' | 'coverUrl'>>;

const text = (value: unknown): string | undefined => (typeof value === 'string' && value.trim() !== '' ? value.trim() : undefined);
const first = (value: unknown): string | undefined => (Array.isArray(value) ? value.map(text).find((v) => v !== undefined) : undefined);
const year = (value: unknown): string | undefined => /(?<!\d)([12]\d{3})(?!\d)/.exec(String(value ?? ''))?.[1];

/** A language tag from a code such as `eng` or an object `{ key: '/languages/eng' }`. */
function language(value: unknown): string | undefined {
  const key = typeof value === 'object' && value !== null ? (value as { key?: unknown }).key : value;
  return typeof key === 'string' ? LANGUAGES[key.replace(/^\/languages\//, '')] : undefined;
}

/** The address of the large cover: from a cover id, else from the ISBN. The plugin never requests the image. */
function cover(ids: unknown, isbn?: string): string | undefined {
  const id = (Array.isArray(ids) ? ids : [ids]).find((c): c is number => typeof c === 'number' && Number.isSafeInteger(c) && c > 0);
  if (id !== undefined) return `${COVER_URL}/b/id/${id}-L.jpg`;
  return isbn === undefined ? undefined : `${COVER_URL}/b/isbn/${isbn}-L.jpg`;
}

/** Leaves out every field that has no value, so an absent field stays absent. */
const present = (fields: Record<string, string | undefined>): Fields => Object.fromEntries(Object.entries(fields).filter(([, v]) => v !== undefined));

// ---- Requests: the cap, the cache and the status mapping -------------------------------------------------------

interface Answer {
  readonly status: number;
  readonly body: string;
}

/** One client per call, because the request cap counts per call. */
class Client {
  private sent = 0;

  async get(url: string, usable: (answer: Answer) => boolean): Promise<Answer> {
    const key = `cache:${url}`;
    const stored = key.length <= 256 ? ((await host.storage.get(key)) as { at?: unknown; status?: unknown; body?: unknown } | null) : null;
    if (stored && typeof stored.at === 'number' && typeof stored.status === 'number' && typeof stored.body === 'string' && Date.now() - stored.at < CACHE_TTL_MS) {
      return { status: stored.status, body: stored.body };
    }
    if (this.sent >= MAX_REQUESTS) throw host.PluginError('network', `a lookup may send at most ${MAX_REQUESTS} requests`);
    this.sent += 1;
    const response = await host.fetch(url, { responseType: 'text' });
    if (response.status === 429) {
      const seconds = Number(response.headers['retry-after']);
      throw host.PluginError('rate-limited', 'the catalogue is busy', { retryAfterSeconds: Number.isFinite(seconds) ? seconds : 60 });
    }
    if (response.status >= 500) throw host.PluginError('network', `the catalogue answered HTTP ${response.status} (server error)`);
    const answer = { status: response.status, body: response.body };
    if (usable(answer) && key.length <= 256 && answer.body.length <= MAX_ENTRY_CHARS) await host.storage.set(key, { at: Date.now(), ...answer });
    return answer;
  }
}

function parseObject(body: string): Record<string, unknown> | undefined {
  try {
    const value: unknown = JSON.parse(body);
    return typeof value === 'object' && value !== null && !Array.isArray(value) ? (value as Record<string, unknown>) : undefined;
  } catch {
    return undefined;
  }
}

const isObject = (answer: Answer): boolean => answer.status === 200 && parseObject(answer.body) !== undefined;

// ---- The ISBN path: confidence 1 ----------------------------------------------------------------------------

async function lookupByIsbn(query: MetadataQuery, client: Client): Promise<MetadataCandidate | undefined> {
  const isbn = normalizeIsbn(query.isbn);
  if (isbn === undefined) return undefined;
  const res = await client.get(`${BASE_URL}/isbn/${isbn}.json`, isObject);
  if (res.status === 404) return undefined;
  const edition = res.status === 200 ? parseObject(res.body) : undefined;
  if (edition === undefined) throw host.PluginError('network', `the catalogue sent an unusable edition (HTTP ${res.status})`);
  const title = text(edition['title']);
  if (title === undefined) return undefined;
  // The work record has the description. It is the second and last request, and a failure only costs the description.
  let work: Record<string, unknown> | undefined;
  const workKey = (edition['works'] as { key?: unknown }[] | undefined)?.[0]?.key;
  if (typeof workKey === 'string' && /^\/works\/\w+$/.test(workKey)) {
    try {
      const answer = await client.get(`${BASE_URL}${workKey}.json`, isObject);
      work = answer.status === 200 ? parseObject(answer.body) : undefined;
    } catch {
      work = undefined;
    }
  }
  const description = work?.['description'];
  return {
    id: String(edition['key'] ?? isbn).replace(/^\/books\//, ''),
    title,
    // The edition names its authors by key only, so the names come from the query.
    authors: [...query.authors],
    availability: 'free',
    confidence: 1,
    ...present({
      description: text(typeof description === 'object' && description !== null ? (description as { value?: unknown }).value : description),
      publisher: first(edition['publishers']),
      releaseDate: year(edition['publish_date']),
      language: language((edition['languages'] as unknown[] | undefined)?.[0]),
      coverUrl: cover(edition['covers'], isbn),
    }),
  };
}

// ---- The text path: confidence below 1 -------------------------------------------------------------------------

const enc = (s: string): string => encodeURIComponent(s).replace(/[!'()*]/g, (c) => `%${c.charCodeAt(0).toString(16).toUpperCase()}`);

async function lookupByText(query: MetadataQuery, client: Client): Promise<MetadataCandidate[]> {
  // Only the title and the first author leave the device. The ISBN and the ASIN are never sent here.
  const author = query.authors[0];
  const authorPart = author === undefined || author === '' ? '' : `&author=${enc(author)}`;
  const url = `${BASE_URL}/search.json?title=${enc(query.title)}${authorPart}&limit=${MAX_CANDIDATES}&fields=key,title,author_name,first_publish_year,cover_i,language,publisher,isbn`;
  const res = await client.get(url, (a) => isObject(a) && Array.isArray(parseObject(a.body)?.['docs']));
  const docs = res.status === 200 ? parseObject(res.body)?.['docs'] : undefined;
  if (!Array.isArray(docs)) throw host.PluginError('network', `the catalogue sent an unusable search answer (HTTP ${res.status})`);
  const seen = new Set<string>();
  const found: MetadataCandidate[] = [];
  for (const doc of docs as Record<string, unknown>[]) {
    const title = text(doc['title']);
    if (typeof doc['key'] !== 'string' || title === undefined) continue;
    const id = doc['key'].replace(/^\/works\//, '');
    if (id === '' || seen.has(id)) continue;
    seen.add(id);
    const authors = Array.isArray(doc['author_name']) ? doc['author_name'].filter((n): n is string => typeof n === 'string') : [];
    const isbn = first(doc['isbn']);
    found.push({
      id,
      title,
      authors,
      availability: 'free',
      confidence: textConfidence(query, title, authors),
      ...present({
        publisher: first(doc['publisher']),
        releaseDate: year(doc['first_publish_year']),
        language: language(first(doc['language'])),
        coverUrl: cover(doc['cover_i'], isbn),
      }),
    });
  }
  // The sort is stable: equal confidence keeps the catalogue's order, so the same answer gives the same list.
  return found.sort((a, b) => b.confidence - a.confidence).slice(0, MAX_CANDIDATES);
}

export default definePlugin(
  {
    apiVersion: '1.0',
    capabilities: ['metadata'],
    permissions: { network: ['catalogue.example.org'], secureStorage: false },
  },
  {
    async lookupMetadata(query): Promise<readonly MetadataCandidate[]> {
      const client = new Client();
      const edition = await lookupByIsbn(query, client);
      return edition === undefined ? lookupByText(query, client) : [edition];
    },
  },
);
