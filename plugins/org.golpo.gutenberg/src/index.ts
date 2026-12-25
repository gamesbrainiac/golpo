// Project Gutenberg, a demonstration `texts` plugin (design D13). `searchTexts` searches the frozen index (4.8);
// `getTextDownload` builds one file descriptor from the same index (4.9): no request, no storage.
// Keep manifest.json, src/golpo-grants.d.ts and this declaration in step.
import { definePlugin } from '@golpoaudio/plugin-sdk';
import type { TextDownloadDescriptor, TextFormat, TextSearchPage } from '@golpoaudio/plugin-sdk/contracts';
import type { ItemId, PageToken, TextSearchQuery } from '@golpoaudio/plugin-sdk/entry-points';
import { CONTACT } from './contact';
import { downloadFile } from './download';
import { hasEbook, searchIndex } from './search';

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

    // One file descriptor, built from the index and the setting; the host's download manager fetches the file.
    async getTextDownload(id: ItemId, format: TextFormat): Promise<TextDownloadDescriptor> {
      const settings = await host.settings.all();
      const file = hasEbook(id) ? downloadFile(id, format, settings.epubImages === true, CONTACT) : undefined;
      if (file === undefined) {
        throw host.PluginError('not-entitled', 'this ebook or format is not in the frozen Gutenberg catalogue', { reason: 'not-found' });
      }
      return { file, format };
    },
  },
);
