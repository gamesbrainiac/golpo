// The LibriVox reference plugin (REF-202: skeleton). The three entry points are placeholders that
// reject with plugin-fault until REF-204 to REF-207 implement them against the recorded fixtures.
// Keep manifest.json, src/golpo-grants.d.ts and this declaration in step.
import { definePlugin } from '@golpo/plugin-sdk';

export default definePlugin(
  {
    apiVersion: '1.0',
    capabilities: ['search', 'source'],
    permissions: {
      network: ['librivox.org', 'archive.org', '*.archive.org', '*.us.archive.org'],
      secureStorage: false,
    },
  },
  {
    async search(): Promise<never> {
      throw new host.PluginError('plugin-fault', 'not implemented yet');
    },

    async getDetails(): Promise<never> {
      throw new host.PluginError('plugin-fault', 'not implemented yet');
    },

    async getDownload(): Promise<never> {
      throw new host.PluginError('plugin-fault', 'not implemented yet');
    },
  },
);
