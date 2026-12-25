// secureStorage without a network permission and without the account capability.
import { definePlugin } from '@golpoaudio/plugin-sdk';

export default definePlugin(
  { apiVersion: '1.0', capabilities: ['metadata'], permissions: { secureStorage: true, network: [] } },
  {
    async lookupMetadata(query) {
      const key = (await host.secureStorage.get('key')) ?? query.isbn ?? query.asin ?? 'none';
      return [{ id: key, title: query.title, authors: query.authors, availability: 'free', confidence: 0.5 }];
    },
  },
);
