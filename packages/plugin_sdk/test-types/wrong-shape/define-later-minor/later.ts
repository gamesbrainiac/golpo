// A plugin that declares API 1.0 cannot use what the (pretend) 1.1 added: the error names the member and the minor.
import { definePlugin } from '@golpoaudio/plugin-sdk';

export default definePlugin(
  { apiVersion: '1.0', capabilities: ['search'] },
  {
    async search() {
      // @wrong: NotInApiMinor<"pretendClipboard", "1.1", "1.0">
      const text = await host.pretendClipboard.read();
      void text;
      return { items: [] };
    },
    async getDetails(id) {
      return { id, title: 'T', authors: [], availability: 'free' };
    },
    // @wrong: NotInApiMinor<"onPretendResume", "1.1", "1.0">
    async onPretendResume() {},
  },
);
