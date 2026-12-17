// Project Gutenberg, a demonstration `texts` plugin (design D13). `searchTexts` searches the frozen index (4.8);
// `getTextDownload` rejects with `not-entitled` reason `not-found` until the descriptors (4.9) are in place.
// Keep manifest.json, src/golpo-grants.d.ts and this declaration in step.
import { definePlugin } from '@golpo/plugin-sdk';
import type { TextSearchPage } from '@golpo/plugin-sdk/contracts';
import type { PageToken, TextSearchQuery } from '@golpo/plugin-sdk/entry-points';
import { searchIndex } from './search';

export default definePlugin(
  {
    apiVersion: '1.0',
    capabilities: ['texts'],
    permissions: {
      network: ['www.gutenberg.org'],
      secureStorage: false,
    },
  },
  {
    // Searches the frozen index: no request, no storage (design D13).
    async searchTexts(query: TextSearchQuery, page: PageToken): Promise<TextSearchPage> {
      const settings = await host.settings.all();
      const setting = settings.language;
      return searchIndex({
        text: query.text,
        author: query.author,
        language: query.language ?? (typeof setting === 'string' ? setting : ''),
        withoutImages: settings.epubImages === true,
        page,
      });
    },

    async getTextDownload() {
      throw host.PluginError('not-entitled', 'the Gutenberg download is not available yet', { reason: 'not-found' });
    },
  },
);
