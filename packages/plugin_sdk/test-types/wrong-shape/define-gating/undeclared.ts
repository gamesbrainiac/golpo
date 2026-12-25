// A search-only plugin: the entry points of every other capability are compile errors that name it.
import { definePlugin } from '@golpoaudio/plugin-sdk';

export const a = definePlugin(
  { apiVersion: '1.0', capabilities: ['search'] },
  {
    async search() {
      return { items: [] };
    },
    async getDetails(id) {
      return { id, title: 'T', authors: [], availability: 'free' };
    },
    // @wrong: RequiresCapability<"source">
    async getDownload() {
      return { files: [] };
    },
    // @wrong: RequiresCapability<"account">
    async signIn() {},
    // @wrong: RequiresCapability<"account">
    async acquire() {
      return { status: 'owned' };
    },
  },
);

// The message names the capability.
export const b = definePlugin(
  { apiVersion: '1.0', capabilities: ['search'] },
  {
    async search() {
      return { items: [] };
    },
    async getDetails(id) {
      return { id, title: 'T', authors: [], availability: 'free' };
    },
    // @wrong: RequiresCapability<"progress-sync">
    async pushProgress() {
      return { accepted: 0 };
    },
    // @wrong: RequiresCapability<"texts">
    async searchTexts() {
      return { items: [] };
    },
    // @wrong: RequiresCapability<"metadata">
    async lookupMetadata() {
      return [];
    },
  },
);
