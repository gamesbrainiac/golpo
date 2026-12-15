// The plugin's one way to reach the network: request spacing across calls, a cap per entry-point call, the status
// mapping (429 and 503 to `rate-limited`, 5xx to `network`) and the 10 minute response cache in `host.storage`.
//
// The sandbox has no timers, so spacing cannot wait: a call that would send a request less than a second after the
// previous one rejects with `rate-limited` and a retry hint of 1 second, unless the cache answers without a request.
// A plugin may set only the reasons `cancelled` and `not-found` and never throws `plugin-fault`, so the detail of a
// failure is in the message and the code is the nearest of the five. Transport failures of `host.fetch`
// (offline, timeout, ...) propagate as the host made them.
//
// Offline fallback: an entry is served whenever it is under 10 minutes old, before any request is made, so a
// device that is offline gets the cached answer of a recent request and `network` reason `offline` (from the host)
// otherwise. Entries older than 10 minutes are never served.
import type { JsonValue } from '@golpo/plugin-sdk/host';

export const SPACING_MS = 1000;
export const CACHE_TTL_MS = 10 * 60 * 1000;
export const MAX_REQUESTS_PER_CALL = 3;
const DEFAULT_RETRY_AFTER_SECONDS = 60;
const MAX_RETRY_AFTER_SECONDS = 3600;

// Cache limits, well inside the 1 MiB / 1000 entry quota of `host.storage`.
const MAX_ENTRIES = 40;
const MAX_ENTRY_BYTES = 192 * 1024;
const CACHE_BUDGET_BYTES = 640 * 1024;

const LAST_REQUEST_KEY = 'lv1.last-request';
const INDEX_KEY = 'lv1.cache-index';
const ENTRY_PREFIX = 'lv1.c.';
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
  at: number;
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

async function readEntry(url: string, now: number): Promise<Entry | undefined> {
  const value = await host.storage.get(keyOf(url));
  if (!isObject(value) || value['url'] !== url) return undefined;
  const { at, status, body } = value;
  if (typeof at !== 'number' || typeof status !== 'number' || typeof body !== 'string') return undefined;
  if (now < at || now - at >= CACHE_TTL_MS) return undefined; // too old, or the device clock went back
  return { url, at, status, body };
}

async function readIndex(): Promise<Row[]> {
  const value = await host.storage.get(INDEX_KEY);
  if (!Array.isArray(value)) return [];
  const rows: Row[] = [];
  for (const row of value) {
    if (isObject(row) && typeof row['key'] === 'string' && typeof row['at'] === 'number' && typeof row['size'] === 'number') {
      rows.push({ key: row['key'], at: row['at'], size: row['size'] });
    }
  }
  return rows;
}

/** Stores an answer; keeps at most `MAX_ENTRIES` entries and `CACHE_BUDGET_BYTES`, evicting the oldest first. */
async function writeEntry(entry: Entry, now: number): Promise<void> {
  const size = utf8Size(entry.url) + utf8Size(entry.body) + 64;
  if (size > MAX_ENTRY_BYTES) return;
  const key = keyOf(entry.url);
  const kept: Row[] = [];
  for (const row of await readIndex()) {
    if (row.key !== key && row.at <= now && now - row.at < CACHE_TTL_MS) kept.push(row);
    else if (row.key !== key) await host.storage.remove(row.key);
  }
  kept.sort((a, b) => a.at - b.at);
  let total = kept.reduce((sum, row) => sum + row.size, 0);
  while (kept.length > 0 && (kept.length >= MAX_ENTRIES || total + size > CACHE_BUDGET_BYTES)) {
    const oldest = kept.shift() as Row;
    total -= oldest.size;
    await host.storage.remove(oldest.key);
  }
  kept.push({ key, at: entry.at, size });
  await host.storage.set(key, { url: entry.url, at: entry.at, status: entry.status, body: entry.body });
  await host.storage.set(INDEX_KEY, kept as unknown as JsonValue);
}

/** Answers of one entry-point call: create one per call, because the request cap counts per call. */
export class Client {
  private sent = 0;

  /**
   * GET `url` as text. A cached answer under 10 minutes old comes back without a request (and without the spacing
   * check). Otherwise: the spacing check (first request of the call only), the request, the status mapping, and,
   * when `usable` accepts the answer, the cache write. `usable` keeps unparseable pages out of the cache.
   */
  async get(url: string, usable: (answer: Answer) => boolean): Promise<Answer> {
    const now = Date.now();
    const cached = await readEntry(url, now);
    if (cached !== undefined) return { status: cached.status, body: cached.body };

    if (this.sent >= MAX_REQUESTS_PER_CALL) {
      throw new host.PluginError('network', `more than ${MAX_REQUESTS_PER_CALL} requests would be needed for one call`);
    }
    if (this.sent === 0) {
      const last = await host.storage.get(LAST_REQUEST_KEY);
      if (typeof last === 'number' && now >= last && now - last < SPACING_MS) {
        throw new host.PluginError('rate-limited', 'catalogue requests are spaced by 1 second', { retryAfterSeconds: SPACING_MS / 1000 });
      }
    }
    this.sent += 1;
    await host.storage.set(LAST_REQUEST_KEY, now);

    const res = await host.fetch(url, { responseType: 'text' });
    if (res.status === 429 || res.status === 503) {
      throw new host.PluginError('rate-limited', `the catalogue answered ${res.status}`, {
        retryAfterSeconds: retryAfterSeconds(res.headers['retry-after'], now),
      });
    }
    if (res.status >= 500) throw new host.PluginError('network', `the catalogue answered ${res.status}`);

    const answer: Answer = { status: res.status, body: res.body };
    if (usable(answer)) {
      try {
        await writeEntry({ url, at: now, ...answer }, now);
      } catch (error) {
        host.log.warn('the response cache could not be written', { error: String(error) });
      }
    }
    return answer;
  }
}
