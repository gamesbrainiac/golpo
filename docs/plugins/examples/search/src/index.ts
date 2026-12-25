// The worked example of the search guide: a search plugin for a sample store. It makes one request per call.
import { definePlugin } from '@golpoaudio/plugin-sdk';
import type { BookDetails, BookItem, SearchPage } from '@golpoaudio/plugin-sdk';

const BASE_URL = 'https://books.example.org';

// The JSON the sample store answers with.
interface StoreBook {
  readonly id: string;
  readonly title: string;
  readonly authors: readonly string[];
  readonly narrators?: readonly string[];
  readonly seconds?: number;
  readonly cover?: string;
  readonly credits?: number;
  readonly description?: string;
  readonly language?: string;
  readonly published?: string;
}

interface SearchAnswer {
  readonly results: readonly StoreBook[];
  readonly next?: number;
}

function toItem(book: StoreBook): BookItem {
  return {
    id: book.id,
    title: book.title,
    authors: [...book.authors],
    narrators: book.narrators ?? null,
    durationSeconds: book.seconds ?? null,
    coverUrl: book.cover ?? null,
    availability: book.credits === undefined ? 'free' : { credits: book.credits },
  };
}

// The plugin reads the body as text and parses it after the status check: an error page that is not JSON must not
// turn into a `network` error with reason `invalid-json` before the plugin can look at the status.

// The page token is the store's page number. The host sends back only tokens this plugin made.
const TOKEN = /^[1-9][0-9]{0,3}$/;

// A failure is one of the five error codes. The detail goes in the message.
function fail(status: number, headers: { readonly [name: string]: string }, what: string): never {
  if (status === 429 || status === 503) {
    const seconds = Number(headers['retry-after']);
    throw host.PluginError('rate-limited', `the store is busy (${what})`, { retryAfterSeconds: Number.isFinite(seconds) ? seconds : 60 });
  }
  throw host.PluginError('network', `the store answered ${what} with HTTP ${status}`);
}

export default definePlugin(
  {
    apiVersion: '1.0',
    capabilities: ['search'],
    permissions: { network: ['books.example.org'], secureStorage: false },
  },
  {
    async search(query, page): Promise<SearchPage> {
      if (page !== null && !TOKEN.test(page)) throw host.PluginError('network', 'unknown page token');
      let url = `${BASE_URL}/search?q=${encodeURIComponent(query.text)}&page=${page ?? '1'}`;
      if (query.author !== undefined) url += `&author=${encodeURIComponent(query.author)}`;
      const response = await host.fetch(url);
      if (response.status !== 200) fail(response.status, response.headers, 'search');
      const answer = JSON.parse(response.body) as SearchAnswer;
      const items = answer.results.map(toItem);
      return answer.next === undefined ? { items } : { items, nextPage: String(answer.next) };
    },

    async getDetails(id): Promise<BookDetails> {
      const response = await host.fetch(`${BASE_URL}/books/${encodeURIComponent(id)}`);
      if (response.status === 404) throw host.PluginError('not-entitled', 'the store no longer lists this book', { reason: 'not-found' });
      if (response.status !== 200) fail(response.status, response.headers, 'details');
      const book = JSON.parse(response.body) as StoreBook;
      return { ...toItem(book), id, description: book.description ?? null, language: book.language ?? null, releaseDate: book.published ?? null };
    },
  },
);
