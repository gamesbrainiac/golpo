// Which host the plugin may use, decided in one place (owner decision of 2026-12-27, design D11 of add-librivox-debrid).
//
// `NETWORK_HOSTS` is `permissions.network` of manifest.json and of the declaration in index.ts (definePlugin needs a
// literal there, so a test keeps the three equal). It ends in `*`, any public website, because TorBox and Premiumize hand
// out download links on servers nobody can list. The app would therefore let the plugin reach any site. The plugin does
// not use that freedom: `usableHost` allows a host outside the named entries only for a link that a provider's API has
// just handed out. `fetchListed` is the only `host.fetch` in the plugin, and a test keeps it so.
import type { FetchOptions, FetchResponse } from '@golpoaudio/plugin-sdk/host';

export const NETWORK_HOSTS: readonly string[] = [
  'librivox.org',
  'archive.org',
  '*.archive.org',
  '*.us.archive.org',
  '*.ca.archive.org',
  'api.torbox.app',
  'www.premiumize.me',
  '*.energycdn.com',
  '*.weur.tb-cdn.st',
  '*.neur.tb-cdn.st',
  '*.ceur.tb-cdn.st',
  '*.nord.tb-cdn.st',
  '*.seur.tb-cdn.st',
  '*',
];

/**
 * What an address is for:
 * - `own-request`: anything the plugin asks for or returns by itself (search, details, the torrent, a provider's API, a
 *   direct archive.org file). Only the named hosts.
 * - `handed-out-link`: a download link in the answer of TorBox's or Premiumize's API to the request the plugin just made.
 *   Any public host.
 */
export type AddressUse = 'own-request' | 'handed-out-link';

/** Last labels that are never a public website: the app refuses the same ones (`specialUseNames`, and `test` under `*`). */
const LOCAL_NAMES: ReadonlySet<string> = new Set([
  'alt', 'arpa', 'corp', 'home', 'internal', 'intranet', 'invalid', 'lan', 'local', 'localdomain', 'localhost', 'onion', 'test',
]);

/** At least two valid labels, the last one starting with a letter (so never an IP address in any spelling) and not local. */
function isPublicName(name: string): boolean {
  const labels = name.split('.');
  const last = labels[labels.length - 1] as string;
  return name.length <= 253 && labels.length >= 2 && labels.every((l) => /^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$/.test(l)) && /^[a-z]/.test(last) && !LOCAL_NAMES.has(last);
}

/** True when a named entry covers `name`; a `*.` entry matches exactly one more label, as the app's list does. */
function isNamed(name: string): boolean {
  return NETWORK_HOSTS.some((entry) =>
    entry.startsWith('*.') ? name.split('.').length === entry.split('.').length && name.endsWith(entry.slice(1)) : name === entry,
  );
}

/**
 * The host of `url` in lower case when the plugin may use that address for `use`, else `undefined`. Always `https`, port
 * 443, no user part, no character that URL parsers read differently, and a public name.
 */
export function usableHost(url: string, use: AddressUse): string | undefined {
  if (/[\\\s\u0000-\u001f\u007f]/.test(url)) return undefined;
  const name = /^https:\/\/([A-Za-z0-9.-]+)(?::443)?(?:[/?#]|$)/i.exec(url)?.[1]?.toLowerCase();
  if (name === undefined || !isPublicName(name)) return undefined;
  return use === 'handed-out-link' || isNamed(name) ? name : undefined;
}

const offList = (): Error => new host.PluginError('network', 'a request to a server that the plugin does not use was stopped');

/** `host.fetch` for everything the plugin asks for: a named host only, also after redirects. No address is in the error. */
export async function fetchListed(url: string, options: FetchOptions): Promise<FetchResponse<unknown>> {
  if (usableHost(url, 'own-request') === undefined) throw offList();
  const answer = (await host.fetch(url, options)) as FetchResponse<unknown>;
  if (usableHost(answer.url, 'own-request') === undefined) throw offList();
  return answer;
}
