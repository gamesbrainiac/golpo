// A declared capability needs every one of its entry points.
import { definePlugin } from '@golpoaudio/plugin-sdk';

// @wrong: Property 'getDetails' is missing
export const a = definePlugin({ apiVersion: '1.0', capabilities: ['search'] }, {
  async search() {
    return { items: [] };
  },
});

// @wrong: Property 'pullProgress' is missing
export const c = definePlugin({ apiVersion: '1.0', capabilities: ['progress-sync'] }, {
  async pushProgress() {
    return { accepted: 0 };
  },
});

// A name that is no entry point at all.
export const d = definePlugin(
  { apiVersion: '1.0', capabilities: ['source'] },
  {
    async getDownload() {
      return { files: [] };
    },
    // @wrong: does not exist in type
    async getDownloads() {
      return { files: [] };
    },
  },
);
