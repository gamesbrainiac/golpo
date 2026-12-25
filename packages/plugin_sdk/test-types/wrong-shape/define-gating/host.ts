// The host object follows the declaration: this plugin has no network, secure storage or account grant.
import { definePlugin } from '@golpoaudio/plugin-sdk';

export default definePlugin(
  { apiVersion: '1.0', capabilities: ['search'] },
  {
    async search() {
      // @wrong: host.fetch needs a network domain in permissions.network
      await host.fetch('https://api.example.org/');
      // @wrong: host.secureStorage needs permissions.secureStorage: true
      await host.secureStorage.get('token');
      return { items: [] };
    },
    async getDetails(id) {
      // @wrong: host.auth needs the account capability (and permissions.signIn)
      await host.auth.openSignIn({ url: 'https://login.example.org/' });
      return { id, title: 'T', authors: [], availability: 'free' };
    },
  },
);
