// The mock store plugin (org.golpo.mockstore): a reference plugin for the repository's test store, which
// lives in tools/mock-store/. DEVELOPMENT ONLY: release builds of the app never include it. Each entry point has its own
// file: signin.ts, signout.ts, account.ts, search.ts, details.ts, acquire.ts and download.ts.
// Keep this file, manifest.json and src/golpo-grants.d.ts in step: definePlugin checks the declaration below
// against the manifest, and the grants file decides which host members the types offer.
import { definePlugin } from '@golpoaudio/plugin-sdk';
import { getAccount } from './account.js';
import { acquire } from './acquire.js';
import { getDownload } from './download.js';
import { getDetails } from './details.js';
import { search } from './search.js';
import { runSignIn } from './signin.js';
import { signOut } from './signout.js';
import type { AccountSummary } from '@golpoaudio/plugin-sdk';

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

    getDetails,

    getDownload,

    async signIn(): Promise<AccountSummary | void> {
      await runSignIn();
    },

    signOut,

    getAccount,

    acquire,
  },
);
