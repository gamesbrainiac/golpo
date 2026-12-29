// The plugin's one way to reach the network: at most 2 requests per call and 60 a minute, the wait after a 429, the
// status mapping (429 to `rate-limited`, every 5xx to `network`) and a 24 hour cache in `host.storage`, which is the
// time the service allows (`cache-control: max-age=86400`).
//
// The sandbox has no timers, so the plugin cannot sleep. It waits by not asking: until the time is over every lookup
// that needs a request fails with `rate-limited` and the seconds that are left, and the host comes back after them. The
// time and the requests of the last minute are in `host.storage`, so that a restart does not forget them. Answers from
// the cache are given at any time, also offline. Failures of `host.fetch` itself (offline, timeout, ...) pass through
// as the host made them.
//
// The cache holds the records as the plugin reads them (record.ts), not the answer: ratings and the rest are never
// stored. The key is the request URL, so a key holds no more than the request sent.
import type { JsonValue } from '@golpoaudio/plugin-sdk/host';
import { readAnswer, type BookRecord } from './record.js';

export const CACHE_TTL_MS = 24 * 60 * 60 * 1000;
export const MAX_REQUESTS_PER_CALL = 2;
export const MAX_REQUESTS_PER_MINUTE = 60;
const MINUTE_MS = 60_000;
const DEFAULT_RETRY_AFTER_SECONDS = 60;
const MAX_RETRY_AFTER_SECONDS = 3600;

// Cache limits, well inside the 1 MiB / 1000 entry quota of `host.storage`.
const MAX_ENTRIES = 200;
const MAX_ENTRY_BYTES = 64 * 1024;
const CACHE_BUDGET_BYTES = 768 * 1024;

const INDEX_KEY = 'anx1.cache-index';
const ENTRY_PREFIX = 'anx1.c.';
const SENT_KEY = 'anx1.sent';
const WAIT_KEY = 'anx1.wait-until';
const MAX_KEY_URL_CHARS = 200;

interface Entry {
  url: string;
  /** When the answer was received. */
  at: number;
  records: BookRecord[];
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

async function readEntry(url: string, now: number): Promise<BookRecord[] | undefined> {
  const key = keyOf(url);
  const value = await host.storage.get(key);
  if (!isObject(value) || value['url'] !== url || typeof value['at'] !== 'number' || !Array.isArray(value['records']) || !fresh(value['at'], now)) return undefined;
  const rows = await readIndex();
  const row = rows.find((r) => r.key === key);
  if (row !== undefined) {
    row.used = now;
    await keep('the lookup cache', () => writeIndex(rows));
  }
  return value['records'] as unknown as BookRecord[];
}

/** A failed write costs a repeated request at worst, so it never fails the lookup. */
async function keep(what: string, write: () => Promise<unknown>): Promise<void> {
  try {
    await write();
  } catch (error) {
    host.log.warn(`${what} could not be written`, { error: String(error) });
  }
}

/** Stores an answer; keeps at most `MAX_ENTRIES` entries and `CACHE_BUDGET_BYTES`, dropping stale entries, then the least recently used. */
async function writeEntry(entry: Entry, now: number): Promise<void> {
  const size = utf8Size(entry.url) + utf8Size(JSON.stringify(entry.records)) + 64;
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
  await host.storage.set(key, entry as unknown as JsonValue);
  await writeIndex(kept);
}

const tooSoon = (message: string, until: number, now: number) =>
  new host.PluginError('rate-limited', message, { retryAfterSeconds: Math.max(1, Math.ceil((until - now) / 1000)) });

/** Throws while the service asked for a pause or this minute's requests are used up; otherwise counts one request. */
async function takeTurn(now: number): Promise<void> {
  const until = await host.storage.get(WAIT_KEY);
  // A time further away than the longest wait was written before the clock went back: it no longer counts.
  if (typeof until === 'number' && until > now && until - now <= MAX_RETRY_AFTER_SECONDS * 1000) {
    throw tooSoon('Audnexus asked for a pause', until, now);
  }
  const stored = await host.storage.get(SENT_KEY);
  const sent = (Array.isArray(stored) ? stored : []).filter((at): at is number => typeof at === 'number' && at <= now && now - at < MINUTE_MS);
  if (sent.length >= MAX_REQUESTS_PER_MINUTE) {
    throw tooSoon(`${MAX_REQUESTS_PER_MINUTE} requests were sent in the last minute`, Math.min(...sent) + MINUTE_MS, now);
  }
  await keep('the count of requests', () => host.storage.set(SENT_KEY, [...sent, now]));
}

/** The requests of one entry-point call: create one per call, because the cap of 2 counts per call. */
export class Client {
  private sent = 0;

  /** The records of a search URL, from the cache when it has an answer under 24 hours old. */
  async search(url: string): Promise<readonly BookRecord[]> {
    const now = Date.now();
    const cached = await readEntry(url, now);
    if (cached !== undefined) return cached;

    if (this.sent >= MAX_REQUESTS_PER_CALL) {
      throw new host.PluginError('network', `more than ${MAX_REQUESTS_PER_CALL} requests would be needed for one lookup`);
    }
    await takeTurn(now);
    this.sent += 1;

    const res = await host.fetch(url, { responseType: 'text' });
    // The answer may have taken seconds: the pause and the age of the entry count from now on.
    const answered = Date.now();
    if (res.status === 429) {
      const seconds = retryAfterSeconds(res.headers['retry-after'] ?? res.headers['x-ratelimit-reset'], answered);
      await keep('the pause', () => host.storage.set(WAIT_KEY, answered + seconds * 1000));
      throw new host.PluginError('rate-limited', 'Audnexus answered 429', { retryAfterSeconds: seconds });
    }
    if (res.status !== 200) throw new host.PluginError('network', `Audnexus answered ${res.status}`);
    const records = readAnswer(res.body);
    if (records === undefined) throw new host.PluginError('network', 'Audnexus sent an answer that is not a list of books');
    await keep('the lookup cache', () => writeEntry({ url, at: answered, records }, answered));
    return records;
  }
}
