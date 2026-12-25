// TEST ONLY: with `apiVersion: '1.1'` (a pretend minor, added by pretend-minor.d.ts) the new members exist.
import { definePlugin } from '@golpoaudio/plugin-sdk';

export default definePlugin(
  { apiVersion: '1.1', capabilities: ['search'] },
  {
    async search() {
      const text: string = await host.pretendClipboard.read();
      host.log.info('clipboard', { text });
      return { items: [] };
    },
    async getDetails(id) {
      return { id, title: 'T', authors: [], availability: 'free' };
    },
    async onPretendResume() {},
  },
);
