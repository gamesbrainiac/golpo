// Gating of the `texts` capability.
import { definePlugin } from '@golpoaudio/plugin-sdk';

// Entry points without declaring `texts`: the message names the capability.
export const undeclared = definePlugin(
  { apiVersion: '1.0', capabilities: ['search'] },
  {
    async search() {
      return { items: [] };
    },
    async getDetails(id) {
      return { id, title: 'T', authors: [], availability: 'free' };
    },
    // @wrong: RequiresCapability<"texts">
    async searchTexts() {
      return { items: [] };
    },
    // @wrong: RequiresCapability<"texts">
    async getTextDownload(_id, format) {
      return { file: { url: 'https://books.example.org/t' }, format };
    },
  },
);

// A texts plugin must implement both entry points.
// @wrong: Property 'getTextDownload' is missing
export const noDownload = definePlugin({ apiVersion: '1.0', capabilities: ['texts'] }, {
  async searchTexts() {
    return { items: [] };
  },
});

// @wrong: Property 'searchTexts' is missing
export const noSearch = definePlugin({ apiVersion: '1.0', capabilities: ['texts'] }, {
  async getTextDownload(_id, format) {
    return { file: { url: 'https://books.example.org/t' }, format };
  },
});

// Declaring texts does not make the audiobook entry points available.
export const audiobookToo = definePlugin(
  { apiVersion: '1.0', capabilities: ['texts'] },
  {
    async searchTexts() {
      return { items: [] };
    },
    async getTextDownload(_id, format) {
      return { file: { url: 'https://books.example.org/t' }, format };
    },
    // @wrong: RequiresCapability<"search">
    async search() {
      return { items: [] };
    },
  },
);
