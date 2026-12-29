// The Audnexus plugin (MET-401): details of a book the user has, from the public Audnexus API. Metadata only, no account.
// Keep manifest.json, src/golpo-grants.d.ts and this declaration in step.
import { definePlugin } from '@golpoaudio/plugin-sdk';
import type { MetadataCandidate, MetadataQuery } from '@golpoaudio/plugin-sdk/plugin';
import { Client } from './client.js';
import { lookup } from './lookup.js';

export default definePlugin(
  {
    apiVersion: '1.0',
    capabilities: ['metadata'],
    permissions: {
      network: ['api.audnex.us', 'm.media-amazon.com'],
      secureStorage: false,
    },
  },
  {
    async lookupMetadata(query: MetadataQuery): Promise<readonly MetadataCandidate[]> {
      // One client per call: it counts the requests of the call (at most 2).
      return lookup(query, await host.settings.get('region'), new Client());
    },
  },
);
