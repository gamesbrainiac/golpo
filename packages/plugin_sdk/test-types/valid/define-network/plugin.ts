// search and source with a network permission: host.fetch is granted; a download descriptor with every
// content key form.
import { definePlugin } from '@golpoaudio/plugin-sdk';
import type { ContentKey, DownloadDescriptor } from '@golpoaudio/plugin-sdk';

const sharedIv: ContentKey = { scheme: 'aes-256-ctr', key: 'a'.repeat(43) + '=', iv: 'b'.repeat(22) + '==' };
const perFile: ContentKey = { scheme: 'aes-128-ctr', key: 'a'.repeat(22) + '==', perFile: true };
const gcm: ContentKey = { scheme: 'aes-256-gcm', key: 'a'.repeat(43) + '=', iv: 'c'.repeat(16), perFile: false };

export default definePlugin(
  { apiVersion: '1.0', capabilities: ['search', 'source'], permissions: { network: ['api.example.org', '*.cdn.example.org'] } },
  {
    async search(query) {
      const res = await host.fetch('https://api.example.org/search?q=' + encodeURIComponent(query.text));
      return { items: [{ id: String(res.status), title: 'T', authors: [], availability: 'owned' }] };
    },
    async getDetails(id) {
      return { id, title: 'T', authors: [], availability: 'free' };
    },
    async getDownload(id): Promise<DownloadDescriptor> {
      return {
        files: [
          {
            url: 'https://a.cdn.example.org/' + id + '.mp3',
            sizeBytes: 100,
            mimeType: 'audio/mpeg',
            sha256: '0'.repeat(64),
            headers: { Authorization: 'Bearer x' },
          },
        ],
        chapters: [{ title: 'One', durationSeconds: 60 }],
        contentKey: [sharedIv, perFile, gcm][id.length % 3],
        expiresAt: '2030-01-01T00:00:00Z',
      };
    },
  },
);
