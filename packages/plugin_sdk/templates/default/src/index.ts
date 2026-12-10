// A sample search plugin. Replace the calls to books.example.org with your store's API and keep
// the manifest, src/golpo-grants.d.ts and fixtures/ in step with what the plugin calls.
import { definePlugin } from '@golpo/plugin-sdk';
import type { BookDetails, BookItem, SearchPage } from '@golpo/plugin-sdk';

const BASE_URL = 'https://books.example.org';

// The JSON the sample store answers with.
interface StoreBook {
  readonly id: string;
  readonly title: string;
  readonly authors: readonly string[];
  readonly description?: string;
}

interface SearchAnswer {
  readonly results: readonly StoreBook[];
}

function toItem(book: StoreBook): BookItem {
  return { id: book.id, title: book.title, authors: [...book.authors], availability: 'free' };
}

export default definePlugin(
  {
    apiVersion: '1.0',
    capabilities: ['search'],
    permissions: { network: ['books.example.org'], secureStorage: false },
  },
  {
    async search(query, page): Promise<SearchPage> {
      void page;
      const response = await host.fetch(`${BASE_URL}/search?q=${encodeURIComponent(query.text)}`, { responseType: 'json' });
      if (response.status !== 200) throw host.PluginError('plugin-fault', `the store answered search with HTTP ${response.status}`);
      const answer = response.body as unknown as SearchAnswer;
      return { items: answer.results.map(toItem), nextPage: null };
    },

    async getDetails(id): Promise<BookDetails> {
      const response = await host.fetch(`${BASE_URL}/books/${encodeURIComponent(id)}`, { responseType: 'json' });
      if (response.status === 404) throw host.PluginError('not-entitled', 'the store no longer lists this book', { reason: 'not-found' });
      if (response.status !== 200) throw host.PluginError('plugin-fault', `the store answered details with HTTP ${response.status}`);
      const book = response.body as unknown as StoreBook;
      return { ...toItem(book), description: book.description ?? null };
    },
  },
);
