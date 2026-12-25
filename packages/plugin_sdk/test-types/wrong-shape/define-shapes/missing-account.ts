// The account capability needs all four entry points (and a project that states network, secure storage and account).
import { definePlugin } from '@golpoaudio/plugin-sdk';

export default definePlugin(
  {
    apiVersion: '1.0',
    capabilities: ['account'],
    permissions: { network: ['a.example.org'], secureStorage: true, signIn: ['a.example.org'] },
  },
  // @wrong: Property 'acquire' is missing
  {
    async signIn() {},
    async signOut() {},
    async getAccount() {
      return { signedIn: false };
    },
  },
);
