// The LibriVox reference plugin. `search` is implemented (REF-204; spacing, caps, cache and error mapping in client.ts, REF-205); `getDetails` and `getDownload` are
// placeholders that reject with plugin-fault until REF-206 and REF-207.
// Keep manifest.json, src/golpo-grants.d.ts and this declaration in step.
import { definePlugin } from '@golpo/plugin-sdk';
import { search } from './search.js';

export default definePlugin(
  {
    apiVersion: '1.0',
    capabilities: ['search', 'source'],
    permissions: {
      network: ['librivox.org', 'archive.org', '*.archive.org', '*.us.archive.org'],
      secureStorage: false,
    },
  },
  {
    search,

    async getDetails(): Promise<never> {
      throw new host.PluginError('plugin-fault', 'not implemented yet');
    },

    async getDownload(): Promise<never> {
      throw new host.PluginError('plugin-fault', 'not implemented yet');
    },
  },
);
