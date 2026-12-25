// progress-sync (and metadata), with a manifest that has permissions.secureStorage: false.
import { definePlugin } from '@golpoaudio/plugin-sdk';

export default definePlugin(
  { apiVersion: '1.0', capabilities: ['progress-sync', 'metadata'], permissions: { secureStorage: false } },
  {
    async lookupMetadata() {
      return [];
    },
    async pushProgress(entries) {
      return { accepted: entries.length };
    },
    async pullProgress(since) {
      return since === null ? [{ bookId: 'b1', positionSeconds: 10, finished: false, updatedAt: '2030-01-01T00:00:00Z' }] : [];
    },
  },
);
