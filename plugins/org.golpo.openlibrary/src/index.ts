// The Open Library reference plugin. `lookupMetadata` does the ISBN lookup (REF-303); the text lookup is a placeholder
// until REF-304 (title and author), REF-305 (candidate fields and covers) and REF-306 (errors, offline
// cache) implement it.
// Keep manifest.json, src/golpo-grants.d.ts and this declaration in step.
import { definePlugin } from '@golpo/plugin-sdk';
import type { MetadataCandidate, MetadataQuery } from '@golpo/plugin-sdk/entry-points';
import { lookupByIsbn } from './isbn.js';
import { lookupByText } from './text.js';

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
    async lookupMetadata(query: MetadataQuery): Promise<readonly MetadataCandidate[]> {
      // A valid ISBN that Open Library knows wins; otherwise (no ISBN, bad checksum, no edition) search by text.
      const edition = await lookupByIsbn(query);
      return edition === undefined ? lookupByText(query) : [edition];
    },
  },
);
