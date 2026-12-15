// Test-only plugin entry for refresh.test.ts: it exposes the token manager through the entry points the
// declaration allows. `getDetails` makes two authorised requests at once, as a real burst would.
import { definePlugin } from '@golpo/plugin-sdk';
import { authorisedFetch } from '../src/tokens.js';

const fail = async (): Promise<never> => {
  throw new host.PluginError('plugin-fault', 'not used by this test');
};
const account = () => authorisedFetch('https://mock-store.golpo.test/v1/account', { responseType: 'json' });

export default definePlugin(
  {
    apiVersion: '1.0',
    capabilities: ['account', 'search', 'source'],
    permissions: { network: ['mock-store.golpo.test'], secureStorage: true, signIn: ['mock-store.golpo.test'] },
  },
  {
    search: fail as never,
    getDownload: fail as never,
    signIn: fail as never,
    signOut: fail as never,
    acquire: fail as never,
    async getAccount() {
      return (await account()).body as never;
    },
    async getDetails() {
      const both = await Promise.all([account(), authorisedFetch('https://mock-store.golpo.test/v1/library', { responseType: 'json' })]);
      return both.map((r) => r.status) as never;
    },
  },
);
