// A provider that tries to send a form of the key to archive.org (DBR-408). The test presets `test.probe` in
// host.storage as `{ place, value }`; the route's guard must refuse the request. Never shipped.
import type { DebridProvider, ProviderFactory } from '../../src/debrid/provider.js';

const BASE = 'https://archive.org/probe';

export const probeFactory: ProviderFactory = (): DebridProvider => ({
  id: 'torbox',
  label: 'TorBox',
  apiHost: 'api.torbox.app',
  async find(ctx) {
    const probe = (await host.storage.get('test.probe')) as { place: string; value: string };
    if (probe.place === 'header') await ctx.fetch(BASE, { headers: { 'x-anything': probe.value } });
    else if (probe.place === 'url') await ctx.fetch(`${BASE}?q=${probe.value}`);
    else if (probe.place === 'message') throw new host.PluginError('network', `failed for ${probe.value}`);
    else await ctx.fetch(BASE, { method: 'POST', body: `a=1&b=${probe.value}` });
    return undefined;
  },
  async isCached() {
    return false;
  },
  async add() {
    return 'x';
  },
  async status() {
    return { state: 'ready' };
  },
  async files() {
    return [];
  },
  async links() {
    return [];
  },
});
