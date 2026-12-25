// The Open Library reference plugin. `lookupMetadata` does the ISBN lookup (REF-303) and the title and author
// lookup (REF-304); REF-305 added candidate fields and covers, REF-306 the client (errors, request cap, offline cache).
// Keep manifest.json, src/golpo-grants.d.ts and this declaration in step.
import { definePlugin } from '@golpoaudio/plugin-sdk';
import type { MetadataCandidate, MetadataQuery } from '@golpoaudio/plugin-sdk/entry-points';
import { Client } from './client.js';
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
      // One client per call: it counts the requests (at most 2) and owns the cache.
      const client = new Client();
      const edition = await lookupByIsbn(query, client);
      return edition === undefined ? lookupByText(query, client) : [edition];
    },
  },
);
