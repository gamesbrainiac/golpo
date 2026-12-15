// The mock store plugin (org.golpo.mockstore): a reference plugin for the repository's test store, which
// lives in tools/mock-store/. signIn (src/signin.ts), getAccount (src/account.ts) and search (src/search.ts) are implemented; the other entry points reject with a plugin fault until
// its implementing task lands (REF-503 records the fixtures, REF-504 to REF-513 implement the entry points).
// Keep this file, manifest.json and src/golpo-grants.d.ts in step: definePlugin checks the declaration below
// against the manifest, and the grants file decides which host members the types offer.
import { definePlugin } from '@golpo/plugin-sdk';
import { getAccount } from './account.js';
import { search } from './search.js';
import { runSignIn } from './signin.js';
import type { AccountSummary, AcquireResult, BookDetails, DownloadDescriptor } from '@golpo/plugin-sdk';

const NOT_IMPLEMENTED = 'not implemented yet';

export default definePlugin(
  {
    apiVersion: '1.0',
    capabilities: ['account', 'search', 'source'],
    permissions: {
      network: ['mock-store.golpo.test'],
      secureStorage: true,
      signIn: ['mock-store.golpo.test'],
    },
  },
  {
    search,

    async getDetails(): Promise<BookDetails> {
      throw new host.PluginError('plugin-fault', NOT_IMPLEMENTED);
    },

    async getDownload(): Promise<DownloadDescriptor> {
      throw new host.PluginError('plugin-fault', NOT_IMPLEMENTED);
    },

    async signIn(): Promise<AccountSummary | void> {
      await runSignIn();
    },

    async signOut(): Promise<void> {
      throw new host.PluginError('plugin-fault', NOT_IMPLEMENTED);
    },

    getAccount,

    async acquire(): Promise<AcquireResult> {
      throw new host.PluginError('plugin-fault', NOT_IMPLEMENTED);
    },
  },
);
