// A FAKE debrid provider for the route tests (DBR-404): it implements `DebridProvider` over a tiny made-up API on
// `api.torbox.app/fake/...` whose answers the tests script as fixtures. It is not TorBox and not Premiumize.
import type { DebridProvider, ProviderContext, ProviderFactory, ProviderFile, TransferStatus } from '../../src/debrid/provider.js';

const API = 'https://api.torbox.app/fake';

function fail(status: number, headers: Record<string, string>, key: string): never {
  if (status === 401) throw new host.PluginError('auth-required', 'Fake did not accept the API key');
  if (status === 403) throw new host.PluginError('not-entitled', 'Fake plan has no room');
  if (status === 429) throw new host.PluginError('rate-limited', 'Fake rate limit', { retryAfterSeconds: Number(headers['retry-after'] ?? 30) });
  if (status === 418) throw new host.PluginError('network', `Fake echoes ${key}`);
  throw new host.PluginError('network', `Fake answered ${status}`);
}

export const fakeFactory: ProviderFactory = (key: string): DebridProvider => {
  const headers = { authorization: `Bearer ${key}` };
  async function call(ctx: ProviderContext, path: string, extra: Record<string, string> = {}, body?: string): Promise<any> {
    const res = await ctx.fetch(`${API}/${path}`, { method: body === undefined ? 'GET' : 'POST', headers: { ...headers, ...extra }, responseType: 'json', ...(body === undefined ? {} : { body }) });
    if (res.status >= 400) fail(res.status, res.headers, key);
    return res.body;
  }
  return {
    id: 'torbox',
    label: 'TorBox',
    apiHost: 'api.torbox.app',
    async find(ctx, infoHash) {
      const answer = await call(ctx, 'find', { 'x-hash': infoHash });
      return typeof answer.id === 'string' ? answer.id : undefined;
    },
    async isCached(ctx, infoHash) {
      return (await call(ctx, 'cached', { 'x-hash': infoHash })).cached === true;
    },
    async add(ctx, torrent, cached) {
      return (await call(ctx, 'add', { 'x-cached': String(cached) }, torrent.base64)).id as string;
    },
    async status(ctx, id): Promise<TransferStatus> {
      const answer = await call(ctx, `status?id=${id}`);
      return answer as TransferStatus;
    },
    async files(ctx, id): Promise<ProviderFile[]> {
      return (await call(ctx, `files?id=${id}`)).files as ProviderFile[];
    },
    async links(ctx, id, files) {
      return (await call(ctx, `links?id=${id}`, {}, JSON.stringify(files.map((f) => f.name)))).links as string[];
    },
  };
};
