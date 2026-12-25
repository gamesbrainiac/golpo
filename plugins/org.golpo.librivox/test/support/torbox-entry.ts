// Test-only plugin entry (DBR-405): runs one method of the real TorBox provider per `getDownload` call, through the
// real `host.fetch`, so test/torbox.test.ts can drive it on the fixtures. `id` is a JSON text `{ op, args }`; the answer
// is `{ ok, value }` or `{ ok: false, code, message, retryAfterSeconds }`. Not shipped: nothing imports this file.
import { definePlugin } from '@golpoaudio/plugin-sdk';
import type { DebridProvider, ProviderContext } from '../../src/debrid/provider.js';
import { torboxFactory } from '../../src/debrid/torbox.js';

let provider: DebridProvider | undefined;
const ctx: ProviderContext = { fetch: (url, options) => host.fetch(url, options ?? {}) as ReturnType<ProviderContext['fetch']> };

export default definePlugin(
  {
    apiVersion: '1.2',
    capabilities: ['search', 'source'],
    permissions: { network: ['api.torbox.app', 'archive.org'], secureStorage: false },
  },
  {
    search: async () => ({ items: [] }) as never,
    getDetails: async () => {
      throw new host.PluginError('not-found', 'unused');
    },
    getDownload: (async (id: string) => {
      const { op, key, args } = JSON.parse(id) as { op: keyof DebridProvider; key: string; args: unknown[] };
      // One provider object per engine, as one route call uses one (`status` leaves the files for `files`).
      provider ??= torboxFactory(key);
      try {
        const method = provider[op] as (...a: unknown[]) => Promise<unknown>;
        // `cachedFiles` sends no request, so it takes no context.
        return { ok: true, value: await (op === 'cachedFiles' ? method.call(provider, ...args) : method.call(provider, ctx, ...args)) };
      } catch (e) {
        if (!(e instanceof host.PluginError)) throw e;
        const error = e as { code: string; message: string; retryAfterSeconds?: number; reason?: string };
        return { ok: false, code: error.code, message: error.message, retryAfterSeconds: error.retryAfterSeconds, reason: error.reason };
      }
    }) as never,
  },
);
