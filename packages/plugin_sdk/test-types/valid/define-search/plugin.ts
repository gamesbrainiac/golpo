// A search plugin: search and getDetails are required, nothing else may be given. Without a network
// permission host.fetch has no use, but host.storage, host.settings and host.log are there.
import { definePlugin } from '@golpoaudio/plugin-sdk';
import type { BookDetails, SearchPage } from '@golpoaudio/plugin-sdk';

export default definePlugin(
  { apiVersion: '1.0', capabilities: ['search'] },
  {
    async search(query, page): Promise<SearchPage> {
      const text: string = query.text;
      const author: string | undefined = query.author;
      const narrator: string | undefined = query.narrator;
      const token: string | null = page;
      host.log.info('search', { text, author: author ?? null, narrator: narrator ?? null, page: token });
      return {
        items: [{ id: 'b1', title: 'A Book', authors: ['An Author'], availability: 'free', tags: ['M4B'] }],
        nextPage: token === null ? 'p2' : undefined,
      };
    },
    async getDetails(id): Promise<BookDetails> {
      const quality = await host.settings.get('quality');
      host.log.debug('details', { id, quality });
      return {
        id,
        title: 'A Book',
        authors: ['An Author'],
        availability: { credits: 3 },
        sampleUrl: 'https://cdn.example.org/sample.mp3',
        sizeBytes: 123456789,
        acquireMethods: ['credit'],
      };
    },
  },
);
