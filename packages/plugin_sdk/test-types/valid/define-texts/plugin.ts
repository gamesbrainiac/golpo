// The texts capability: text items have no availability, and a text download has no content key.
import { definePlugin } from '@golpoaudio/plugin-sdk';

export default definePlugin(
  { apiVersion: '1.0', capabilities: ['texts'], permissions: { network: ['texts.example.org'] } },
  {
    async searchTexts(query, page) {
      const language: string | undefined = query.language;
      host.log.info('texts', { language: language ?? null, page });
      return {
        items: [
          {
            id: 't1',
            title: 'A Text',
            authors: ['An Author'],
            formats: [{ format: 'epub', sizeBytes: 1000 }, { format: 'txt' }],
          },
        ],
      };
    },
    async getTextDownload(id, format) {
      return { file: { url: 'https://texts.example.org/' + id + '.' + format, sizeBytes: 1000 }, format };
    },
  },
);
