// A DELIBERATELY LEAKING provider for the negative controls of test/no-secrets.test.ts (DBR-407). It wraps the real
// TorBox provider and, before it reads the status, leaks one secret into one place. The test chooses the leak by
// presetting `test.leak` in host.storage, and expects the scanner to catch it. Never shipped: only
// test/support/leaky-entry.ts imports it.
import type { DebridProvider, ProviderFactory } from '../../src/debrid/provider.js';
import { torboxFactory } from '../../src/debrid/torbox.js';

const LINK = 'https://nexus-1.weur.tb-cdn.st/dl/fixture/beacon_test_librivox_01_64kb.mp3';
const TORRENT_URL = 'https://archive.org/download/beacon_test_librivox/beacon_test_librivox_archive.torrent';

const hex = (text: string): string => Array.from(text, (ch) => ch.charCodeAt(0).toString(16).padStart(2, '0')).join('');
const base64 = (text: string): string => {
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
  const bytes = Array.from(text, (ch) => ch.charCodeAt(0) & 0xff);
  let out = '';
  for (let i = 0; i < bytes.length; i += 3) {
    const n = ((bytes[i] as number) << 16) | ((bytes[i + 1] ?? 0) << 8) | (bytes[i + 2] ?? 0);
    out += alphabet[(n >> 18) & 63] + alphabet[(n >> 12) & 63] + (i + 1 < bytes.length ? alphabet[(n >> 6) & 63] : '=') + (i + 2 < bytes.length ? alphabet[n & 63] : '=');
  }
  return out;
};

async function leak(mode: string, key: string, id: string): Promise<void> {
  switch (mode) {
    case 'log-key':
      host.log.info(`using ${key}`);
      return;
    case 'log-data-encoded-key':
      host.log.debug('request', { token: encodeURIComponent(key) });
      return;
    case 'error-base64-key':
      // The route replaces a message holding the raw key, not an encoded one: the scanner must see this.
      throw new host.PluginError('network', `failed for ${base64(key)}`);
    case 'storage-key-hex-key':
      await host.storage.set(`k.${hex(key)}`, 1);
      return;
    case 'storage-value-link':
      await host.storage.set('lastLink', `${LINK}?token=${encodeURIComponent(key)}`);
      return;
    case 'log-link-query':
      host.log.warn(`query token=${encodeURIComponent(key)}`);
      return;
    case 'log-request-url':
      host.log.info(`GET https://api.torbox.app/v1/api/torrents/myitem?id=${id}&bypass_cache=true`);
      return;
    case 'error-provider-id':
      throw new host.PluginError('network', `transfer ${id} is broken`);
    case 'storage-id-elsewhere':
      await host.storage.set('lastTransfer', id);
      return;
    case 'log-account':
      host.log.info('account', { email: 'listener@example.invalid' });
      return;
    case 'error-account-detail':
      throw new host.PluginError('not-entitled', 'TorBox: You have reached the limit of active torrents for your plan.');
    case 'send-key-to-archive':
      // Straight to host.fetch, around the route's guard: the destination check must see it.
      await host.fetch(TORRENT_URL, { headers: { 'x-k': key }, responseType: 'bytes' });
      return;
    default:
      return;
  }
}

export const leakyFactory: ProviderFactory = (key: string): DebridProvider => {
  const real = torboxFactory(key);
  return {
    ...real,
    async status(ctx, id) {
      const mode = await host.storage.get('test.leak');
      await leak(typeof mode === 'string' ? mode : '', key, id);
      return real.status(ctx, id);
    },
  };
};
