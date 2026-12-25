// texts declared together with search and source: the entry points of all three capabilities are required.
import { definePlugin } from '@golpoaudio/plugin-sdk';

export default definePlugin(
  { apiVersion: '1.0', capabilities: ['search', 'source', 'texts'], permissions: { network: ['books.example.org'] } },
  {
    async search() {
      return { items: [{ id: 'b1', title: 'A Book', authors: [], availability: 'free' }] };
    },
    async getDetails(id) {
      return { id, title: 'A Book', authors: [], availability: 'free' };
    },
    async getDownload(id) {
      return { files: [{ url: 'https://books.example.org/' + id + '.mp3', sizeBytes: 1000, mimeType: 'audio/mpeg' }] };
    },
    async searchTexts(query) {
      return { items: [{ id: 't1', title: query.text, authors: ['A'], formats: [{ format: 'txt' }] }] };
    },
    async getTextDownload(id, format) {
      return { file: { url: 'https://books.example.org/' + id + '.' + format }, format };
    },
  },
);
