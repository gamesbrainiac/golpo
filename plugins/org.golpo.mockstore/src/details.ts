// getDetails of the mock store plugin: the search fields plus description, language, release date, series,
// chapters, the store's unauthenticated sample address, the total size of the selected quality and acquireMethods.
// There is no price anywhere: the store has none.
//
// The title comes from the public GET /v1/titles/<id>?marketplace=<m> as a plain request, signed in or not.
// Signed in, the account (through getAccount, the same path as the account entry point: one implementation of the
// balance) and the library (through availability.ts, shared with search) are read in the same burst; signed out
// nothing is owned and no balance is read. acquireMethods is ['credit'] only when the title is credit-eligible, not
// owned and the account has at least one credit; it is empty when owned, when the balance is 0 and when signed out.
//
// A title the store does not know (404, also one not on sale in the marketplace) and a title that is neither owned
// nor credit-eligible (search omits it too) reject with not-entitled reason not-found. Other statuses are mapped as
// everywhere else (status.ts).
import { getAccount } from './account.js';
import { availabilityOf, formatTags, ownedIds, query, signedIn } from './availability.js';
import { STORE_ORIGIN } from './keys.js';
import { marketplace, quality } from './settings.js';
import { throwOnFault, unusable } from './status.js';
import type { AcquireMethod, BookDetails, Chapter, Series } from '@golpoaudio/plugin-sdk';

const isStrings = (v: unknown): v is string[] => Array.isArray(v) && v.every((x) => typeof x === 'string');
const isCount = (v: unknown): v is number => typeof v === 'number' && Number.isInteger(v) && v >= 0;
const notFound = (): Error => new host.PluginError('not-entitled', 'The store has no such title for this account', { reason: 'not-found' });

interface StoreChapter {
  title?: unknown;
  durationSeconds?: unknown;
  audio?: Record<string, { sizeBytes?: unknown } | undefined>;
}
interface StoreDetails {
  id?: unknown;
  title?: unknown;
  authors?: unknown;
  narrators?: unknown;
  language?: unknown;
  releaseDate?: unknown;
  description?: unknown;
  durationSeconds?: unknown;
  creditEligible?: unknown;
  coverPath?: unknown;
  samplePath?: unknown;
  audioMimeType?: unknown;
  series?: { name?: unknown; position?: unknown };
  qualities?: Record<string, { sizeBytes?: unknown } | undefined>;
  chapters?: unknown;
}

/** The total size of the selected quality: the store's total, else the sum of the chapters' sizes of that quality. */
function totalSize(raw: StoreDetails, q: string, chapters: StoreChapter[] | undefined): number | undefined {
  const total = raw.qualities?.[q]?.sizeBytes;
  if (isCount(total)) return total;
  if (chapters === undefined || chapters.length === 0) return undefined;
  let sum = 0;
  for (const c of chapters) {
    const size = c.audio?.[q]?.sizeBytes;
    if (!isCount(size)) return undefined;
    sum += size;
  }
  return sum;
}

export async function getDetails(id: string): Promise<BookDetails> {
  const burst = (await signedIn()) ? Promise.all([getAccount(), ownedIds()]) : Promise.resolve(null);
  const titleRequest = host.fetch(STORE_ORIGIN + '/v1/titles/' + encodeURIComponent(id) + '?' + query({ marketplace: await marketplace() }), {
    method: 'GET',
    responseType: 'json',
  });
  const [answer, personal] = await Promise.all([titleRequest, burst]);
  if (answer.status === 404) throw notFound();
  throwOnFault(answer, 'the title request');
  const raw = answer.body as StoreDetails | null;
  if (answer.status !== 200 || raw === null || typeof raw !== 'object' || raw.id !== id || typeof raw.title !== 'string' || !isStrings(raw.authors)) {
    throw unusable(answer, 'the title request');
  }

  const owned = personal !== null && personal[1].has(id);
  const availability = availabilityOf(owned, raw.creditEligible);
  if (availability === undefined) throw notFound();

  const details: BookDetails = { id, title: raw.title, authors: raw.authors, availability };
  if (isStrings(raw.narrators)) details.narrators = raw.narrators;
  if (isCount(raw.durationSeconds)) details.durationSeconds = raw.durationSeconds;
  if (typeof raw.coverPath === 'string' && raw.coverPath.startsWith('/')) details.coverUrl = STORE_ORIGIN + raw.coverPath;
  const tags = formatTags(raw.audioMimeType);
  if (tags !== undefined) details.tags = tags;
  if (typeof raw.description === 'string') details.description = raw.description;
  if (typeof raw.language === 'string') details.language = raw.language;
  if (typeof raw.releaseDate === 'string') details.releaseDate = raw.releaseDate;
  if (typeof raw.samplePath === 'string' && raw.samplePath.startsWith('/')) details.sampleUrl = STORE_ORIGIN + raw.samplePath;
  if (raw.series !== undefined && raw.series !== null && typeof raw.series.name === 'string') {
    const series: Series = { name: raw.series.name };
    if (isCount(raw.series.position)) series.position = raw.series.position;
    details.series = series;
  }

  const storeChapters = Array.isArray(raw.chapters) ? (raw.chapters as StoreChapter[]) : undefined;
  if (storeChapters !== undefined) {
    const chapters: Chapter[] = [];
    for (const c of storeChapters) {
      if (c === null || typeof c !== 'object' || typeof c.title !== 'string') continue;
      chapters.push(isCount(c.durationSeconds) ? { title: c.title, durationSeconds: c.durationSeconds } : { title: c.title });
    }
    if (chapters.length > 0) details.chapters = chapters;
  }
  const size = totalSize(raw, await quality(), storeChapters);
  if (size !== undefined) details.sizeBytes = size;

  const credits = personal === null ? 0 : (personal[0].signedIn ? (personal[0].creditBalance ?? 0) : 0);
  const methods: AcquireMethod[] = !owned && raw.creditEligible === true && credits >= 1 ? ['credit'] : [];
  details.acquireMethods = methods;
  return details;
}
