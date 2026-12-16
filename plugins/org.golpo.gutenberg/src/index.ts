// Project Gutenberg, a demonstration `texts` plugin (design D13, task 4.5). Both entry points reject
// with `not-entitled` reason `not-found` until the frozen catalogue (4.7), the search (4.8) and the
// descriptors (4.9) are in place. Keep manifest.json, src/golpo-grants.d.ts and this declaration in step.
import { definePlugin } from '@golpo/plugin-sdk';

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
    async searchTexts() {
      throw host.PluginError('not-entitled', 'the Gutenberg search is not available yet', { reason: 'not-found' });
    },

    async getTextDownload() {
      throw host.PluginError('not-entitled', 'the Gutenberg download is not available yet', { reason: 'not-found' });
    },
  },
);
