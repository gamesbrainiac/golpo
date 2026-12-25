// The worked example of the progress-sync guide: reading positions kept with a sample sync service. Each call makes one
// request. The service has no sign-in: a service that needs one is the case of the `account` capability.
import { definePlugin } from '@golpoaudio/plugin-sdk';
import type { ProgressEntry, PushProgressResult } from '@golpoaudio/plugin-sdk';

const BASE_URL = 'https://sync.example.org/v1/progress';

// The JSON the sample service speaks. It counts time in seconds since 1970 and calls a book `book`.
interface ServiceItem {
  readonly book: string;
  readonly seconds: number;
  readonly done: boolean;
  readonly at: number;
}

interface PullAnswer {
  readonly items: readonly ServiceItem[];
}

interface PushAnswer {
  readonly stored: number;
}

const MAX_POSITION_SECONDS = 31_536_000;

function toServiceItem(entry: ProgressEntry): ServiceItem {
  return { book: entry.bookId, seconds: entry.positionSeconds, done: entry.finished, at: Math.floor(Date.parse(entry.updatedAt) / 1000) };
}

// Returns undefined for an item the host would drop anyway. A time that does not parse must never reach
// `toISOString`, which throws a RangeError, and an exception is a plugin fault.
function toEntry(item: ServiceItem): ProgressEntry | undefined {
  const updatedAt = new Date(item.at * 1000);
  if (typeof item.book !== 'string' || item.book === '' || Number.isNaN(updatedAt.getTime())) return undefined;
  if (!Number.isFinite(item.seconds) || item.seconds < 0 || item.seconds > MAX_POSITION_SECONDS) return undefined;
  return { bookId: item.book, positionSeconds: item.seconds, finished: item.done, updatedAt: updatedAt.toISOString() };
}

// A failure is one of the five error codes. The detail goes in the message.
function fail(status: number, headers: { readonly [name: string]: string }, what: string): never {
  if (status === 429 || status === 503) {
    const seconds = Number(headers['retry-after']);
    throw host.PluginError('rate-limited', `the sync service is busy (${what})`, { retryAfterSeconds: Number.isFinite(seconds) ? seconds : 60 });
  }
  throw host.PluginError('network', `the sync service answered ${what} with HTTP ${status}`);
}

export default definePlugin(
  {
    apiVersion: '1.0',
    capabilities: ['progress-sync'],
    permissions: { network: ['sync.example.org'], secureStorage: false },
  },
  {
    async pushProgress(entries): Promise<PushProgressResult> {
      const response = await host.fetch(BASE_URL, {
        method: 'PUT',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ items: entries.map(toServiceItem) }),
      });
      if (response.status !== 200) fail(response.status, response.headers, 'the push');
      const answer = JSON.parse(response.body) as PushAnswer;
      // The service keeps the newer entry when it already has one. It still counts that entry as stored, so a
      // batch the service has seen in full is accepted in full. The host offers a partly accepted batch again.
      return { accepted: Math.max(0, Math.min(entries.length, Math.trunc(answer.stored))) };
    },

    async pullProgress(since): Promise<ProgressEntry[]> {
      const response = await host.fetch(since === null ? BASE_URL : `${BASE_URL}?since=${encodeURIComponent(since)}`);
      if (response.status !== 200) fail(response.status, response.headers, 'the pull');
      const answer = JSON.parse(response.body) as PullAnswer;
      return answer.items.flatMap((item) => toEntry(item) ?? []);
    },
  },
);
