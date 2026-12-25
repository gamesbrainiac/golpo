// The plugin's one way to reach the network (REF-306): a cap of 2 requests per entry-point call, the status mapping
// (429 to `rate-limited`, every 5xx including 503 to `network`) and a 24 hour LRU cache of answers in `host.storage`.
//
// A plugin may set only the reasons `cancelled` and `not-found` and never throws `plugin-fault`, so the detail of a
// failure is in the message and the code is the nearest of the five. Transport failures of `host.fetch` (offline,
// timeout, ...) propagate as the host made them, so an offline device gets `network` reason `offline`.
//
// What is cached: the raw 200 answers (text), keyed by the request URL, so a key never holds more than the request
// itself sent and the candidates are mapped again from the answer (the ISBN path puts the query's authors into the
// candidate, which a cache keyed by the sent values could not reproduce). Only answers the caller accepts as usable
// are stored, so a failed work request or a page that does not parse never poisons the cache.
//
// Offline fallback: an entry under 24 hours old is served before any request is made, so a device that is offline
// gets the cached answer of an identical lookup and `network` reason `offline` (from the host) otherwise. Entries
// older than 24 hours are never served. Reading an entry marks it as recently used; when the cache is full the
// least recently used entry goes first.
import type { JsonValue } from '@golpoaudio/plugin-sdk/host';

export const CACHE_TTL_MS = 24 * 60 * 60 * 1000;
export const MAX_REQUESTS_PER_CALL = 2;
const DEFAULT_RETRY_AFTER_SECONDS = 60;
const MAX_RETRY_AFTER_SECONDS = 3600;

// Cache limits, well inside the 1 MiB / 1000 entry quota of `host.storage`. An ISBN lookup uses two entries.
const MAX_ENTRIES = 200;
const MAX_ENTRY_BYTES = 64 * 1024;
const CACHE_BUDGET_BYTES = 768 * 1024;

const INDEX_KEY = 'ol1.cache-index';
const ENTRY_PREFIX = 'ol1.c.';
const MAX_KEY_URL_CHARS = 200;

/** What a request answered, as far as the plugin cares. */
export interface Answer {
  status: number;
  body: string;
}

interface Entry extends Answer {
  url: string;
  at: number;
}

interface Row {
  key: string;
  /** When the answer was received (the entry's age). */
  at: number;
  /** When the entry was last used (LRU order). */
  used: number;
  size: number;
}

const isObject = (value: unknown): value is Record<string, unknown> => typeof value === 'object' && value !== null && !Array.isArray(value);

function utf8Size(text: string): number {
  let bytes = 0;
  for (let i = 0; i < text.length; i += 1) {
    const code = text.charCodeAt(i);
    if (code < 0x80) bytes += 1;
    else if (code < 0x800) bytes += 2;
    else if (code >= 0xd800 && code <= 0xdbff) {
      bytes += 4;
      i += 1;
    } else bytes += 3;
  }
  return bytes;
}

function hash(text: string): string {
  let h = 0x811c9dc5;
  for (let i = 0; i < text.length; i += 1) {
    h ^= text.charCodeAt(i);
    h = Math.imul(h, 0x01000193) >>> 0;
  }
  return h.toString(16);
}

/** The storage key of a URL: the URL itself when short, else a hash (the entry holds the URL to check). */
const keyOf = (url: string): string => ENTRY_PREFIX + (url.length <= MAX_KEY_URL_CHARS ? url : `h${url.length}.${hash(url)}`);

/** Seconds from a `Retry-After` header (whole seconds or an HTTP date), 60 when absent or unreadable. */
export function retryAfterSeconds(header: string | undefined, now: number): number {
  const value = (header ?? '').trim();
  let seconds = DEFAULT_RETRY_AFTER_SECONDS;
  if (/^\d{1,9}$/.test(value)) seconds = Number(value);
  else if (value !== '') {
    const date = Date.parse(value);
    if (Number.isFinite(date)) seconds = Math.ceil((date - now) / 1000);
  }
  return Math.min(Math.max(seconds, 1), MAX_RETRY_AFTER_SECONDS);
}

const fresh = (at: number, now: number): boolean => now >= at && now - at < CACHE_TTL_MS; // not too old, not from the future

async function readIndex(): Promise<Row[]> {
  const value = await host.storage.get(INDEX_KEY);
  if (!Array.isArray(value)) return [];
  const rows: Row[] = [];
  for (const row of value) {
    if (isObject(row) && typeof row['key'] === 'string' && typeof row['at'] === 'number' && typeof row['used'] === 'number' && typeof row['size'] === 'number') {
      rows.push({ key: row['key'], at: row['at'], used: row['used'], size: row['size'] });
    }
  }
  return rows;
}

const writeIndex = (rows: Row[]) => host.storage.set(INDEX_KEY, rows as unknown as JsonValue);

async function readEntry(url: string, now: number): Promise<Entry | undefined> {
  const key = keyOf(url);
  const value = await host.storage.get(key);
  if (!isObject(value) || value['url'] !== url) return undefined;
  const { at, status, body } = value;
  if (typeof at !== 'number' || typeof status !== 'number' || typeof body !== 'string' || !fresh(at, now)) return undefined;
  const rows = await readIndex();
  const row = rows.find((r) => r.key === key);
  if (row !== undefined) {
    row.used = now;
    await writeIndex(rows);
  }
  return { url, at, status, body };
}

/** Stores an answer; keeps at most `MAX_ENTRIES` entries and `CACHE_BUDGET_BYTES`, dropping stale entries, then the least recently used. */
async function writeEntry(entry: Entry, now: number): Promise<void> {
  const size = utf8Size(entry.url) + utf8Size(entry.body) + 64;
  if (size > MAX_ENTRY_BYTES) return;
  const key = keyOf(entry.url);
  const kept: Row[] = [];
  for (const row of await readIndex()) {
    if (row.key !== key && fresh(row.at, now)) kept.push(row);
    else if (row.key !== key) await host.storage.remove(row.key);
  }
  kept.sort((a, b) => a.used - b.used);
  let total = kept.reduce((sum, row) => sum + row.size, 0);
  while (kept.length > 0 && (kept.length >= MAX_ENTRIES || total + size > CACHE_BUDGET_BYTES)) {
    const oldest = kept.shift() as Row;
    total -= oldest.size;
    await host.storage.remove(oldest.key);
  }
  kept.push({ key, at: entry.at, used: now, size });
  await host.storage.set(key, { url: entry.url, at: entry.at, status: entry.status, body: entry.body });
  await writeIndex(kept);
}

/** Answers of one entry-point call: create one per call, because the request cap counts per call. */
export class Client {
  private sent = 0;

  /**
   * GET `url` as text. A cached answer under 24 hours old comes back without a request. Otherwise: the request,
   * the status mapping, and, when `usable` accepts the answer, the cache write. `usable` keeps failed and
   * unparseable answers out of the cache.
   */
  async get(url: string, usable: (answer: Answer) => boolean): Promise<Answer> {
    const now = Date.now();
    const cached = await readEntry(url, now);
    if (cached !== undefined) return { status: cached.status, body: cached.body };

    if (this.sent >= MAX_REQUESTS_PER_CALL) {
      throw new host.PluginError('network', `more than ${MAX_REQUESTS_PER_CALL} requests would be needed for one lookup`);
    }
    this.sent += 1;

    const res = await host.fetch(url, { responseType: 'text' });
    if (res.status === 429) {
      throw new host.PluginError('rate-limited', `Open Library answered ${res.status}`, {
        retryAfterSeconds: retryAfterSeconds(res.headers['retry-after'], now),
      });
    }
    if (res.status >= 500) throw new host.PluginError('network', `Open Library answered ${res.status} (server error)`);

    const answer: Answer = { status: res.status, body: res.body };
    if (usable(answer)) {
      try {
        await writeEntry({ url, at: now, ...answer }, now);
      } catch (error) {
        host.log.warn('the lookup cache could not be written', { error: String(error) });
      }
    }
    return answer;
  }
}
