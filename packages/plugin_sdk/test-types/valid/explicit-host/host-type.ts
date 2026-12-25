// The Host<G> type can be used without the global: libraries and helpers take a host parameter.
import type { Host, HostAuth, HostFetch, NotGranted } from '@golpoaudio/plugin-sdk';
import type { JsonValue } from '@golpoaudio/plugin-sdk/host';
import type { SearchPage } from '@golpoaudio/plugin-sdk/contracts';

type Searchable = Host<{ network: true }>;

export async function fetchTitle(h: Searchable, id: string): Promise<string> {
  const res = await h.fetch('https://api.example.org/v1/books/' + id, { responseType: 'json' });
  const body: JsonValue = res.body;
  h.log.info('title', { id });
  return (body as { title?: string } | null)?.title ?? '';
}

export function everything(h: Host<{ network: true; secureStorage: true; account: true }>): [HostFetch, HostAuth] {
  void h.secureStorage.get('x');
  return [h.fetch, h.auth];
}

// A `boolean` that is not the literal `true` grants nothing.
export function unknownGrant(h: Host<{ network: boolean }>): NotGranted<string> {
  return h.fetch;
}

// A plain Host<> is the always-granted part.
export function plain(h: Host): string {
  return h.apiVersion;
}

// Every Host<G> can be used where the base members are enough.
export function useBase(h: Host<{ account: true }>): Promise<null> {
  return h.storage.set('a', [1, 2]);
}

export const page: SearchPage = { items: [] };
