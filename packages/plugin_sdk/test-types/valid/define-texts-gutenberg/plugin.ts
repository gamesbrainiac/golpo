// The shape the Project Gutenberg plugin has (TXT-402): capability `texts` alone, no search or source, both
// entry points with annotated results, the exported helper types, and the errors a plugin throws.
import { definePlugin } from '@golpoaudio/plugin-sdk';
import type {
  ItemId,
  PageToken,
  TextDownloadDescriptor,
  TextFormat,
  TextFormatOffer,
  TextItem,
  TextSearchPage,
  TextSearchQuery,
} from '@golpoaudio/plugin-sdk';

const FORMATS: readonly TextFormat[] = ['epub', 'mobi', 'txt'];

function offers(id: string): TextFormatOffer[] {
  return FORMATS.map((format) => ({ format, sizeBytes: 1000 + id.length, label: format === 'epub' ? 'With images' : undefined }));
}

export default definePlugin(
  {
    apiVersion: '1.0',
    capabilities: ['texts'],
    permissions: { network: ['gutenberg.org', 'www.gutenberg.org'], secureStorage: false },
  },
  {
    async searchTexts(query: TextSearchQuery, page: PageToken): Promise<TextSearchPage> {
      const language: string | undefined = query.language;
      const res = await host.fetch(
        'https://www.gutenberg.org/ebooks/search.opds/?query=' + encodeURIComponent(query.text) + '&start=' + (page ?? '1'),
        { headers: { Accept: 'application/atom+xml' } },
      );
      if (res.status === 429) throw new host.PluginError('rate-limited', 'Slow down', { retryAfterSeconds: 30 });
      const item: TextItem = {
        id: '345',
        title: 'Dracula',
        authors: ['Stoker, Bram'],
        language: language ?? 'en',
        formats: offers('345'),
      };
      return { items: [item], nextPage: page === null ? '26' : undefined };
    },
    async getTextDownload(id: ItemId, format: TextFormat): Promise<TextDownloadDescriptor> {
      if (!FORMATS.includes(format)) throw new host.PluginError('not-entitled', 'That text has no such format', { reason: 'not-found' });
      return {
        file: { url: 'https://www.gutenberg.org/ebooks/' + id + '.' + format, sizeBytes: 104857600 },
        format,
        expiresAt: undefined,
      };
    },
  },
);
