// The Open Library reference plugin. `lookupMetadata` is a placeholder that rejects with plugin-fault until
// REF-303 (ISBN), REF-304 (title and author), REF-305 (candidate fields and covers) and REF-306 (errors, offline
// cache) implement it.
// Keep manifest.json, src/golpo-grants.d.ts and this declaration in step.
import { definePlugin } from '@golpo/plugin-sdk';

export default definePlugin(
  {
    apiVersion: '1.0',
    capabilities: ['metadata'],
    permissions: {
      network: ['openlibrary.org', 'covers.openlibrary.org'],
      secureStorage: false,
    },
  },
  {
    async lookupMetadata(): Promise<never> {
      throw new host.PluginError('plugin-fault', 'not implemented yet');
    },
  },
);
