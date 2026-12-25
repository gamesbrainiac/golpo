// The account capability: signIn, signOut, getAccount and acquire; host.auth needs permissions.signIn,
// which needs the account capability.
import { definePlugin } from '@golpoaudio/plugin-sdk';

type Equal<A, B> = (<T>() => T extends A ? 1 : 2) extends <T>() => T extends B ? 1 : 2 ? true : false;

export default definePlugin(
  {
    apiVersion: '1.0',
    capabilities: ['account'],
    permissions: { network: ['api.example.org', 'login.example.org'], secureStorage: true, signIn: ['login.example.org'] },
  },
  {
    async signIn() {
      const result = await host.auth.openSignIn({ url: 'https://login.example.org/?redirect_uri=' + host.auth.callbackUrl });
      await host.secureStorage.set('token', result.callbackUrl);
      await host.fetch('https://api.example.org/token');
      return { signedIn: true, displayName: 'Reader', creditBalance: 3, ownedCount: 0 };
    },
    async signOut() {
      await host.secureStorage.remove('token');
    },
    async getAccount() {
      return (await host.secureStorage.get('token')) === null ? { signedIn: false } : { signedIn: true, creditBalance: 3 };
    },
    async acquire(id, method, options) {
      // The third parameter is exactly { confirmationToken: string } (the BDD scenario "Acquire receives the confirmation token").
      const exact: Equal<typeof options, { confirmationToken: string }> = true;
      void exact;
      const m: 'credit' = method;
      const headers = { 'Idempotency-Key': options.confirmationToken };
      await host.fetch('https://api.example.org/books/' + id + '/acquire', { method: 'POST', headers, body: m });
      return { status: 'owned' };
    },
  },
);
