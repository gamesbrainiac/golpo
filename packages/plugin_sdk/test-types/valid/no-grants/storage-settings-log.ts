// A plugin whose manifest grants nothing extra (no network, no secure storage, no account) still has
// apiVersion, PluginError, log, storage, settings and crypto.
import type { JsonValue, PluginError, SettingValue } from '@golpoaudio/plugin-sdk';

type SearchRecord = { text: string; page: string | null; count: number };

export async function remember(text: string, page: string | null): Promise<number> {
  const previous = await host.storage.get('searchCount');
  const searches = (typeof previous === 'number' ? previous : 0) + 1;
  const record: SearchRecord = { text, page, count: searches };
  const done: null = await host.storage.set('searchCount', searches);
  await host.storage.set('lastSearch', record);
  await host.storage.set('nested', { list: [1, 'two', null, { three: true }], maybe: undefined });
  const keys: string[] = await host.storage.keys();
  for (const key of keys) {
    const value: JsonValue = await host.storage.get(key);
    if (value === null) await host.storage.remove(key);
  }
  void done;
  return searches;
}

export async function readSettings(): Promise<number> {
  const all = await host.settings.all();
  const pageSize = all['pageSize'];
  const region: SettingValue | null = await host.settings.get('region');
  const adult = all['adult'] ? 1 : 0;
  return (typeof pageSize === 'number' ? pageSize : 20) + (region === null ? 0 : 1) + adult;
}

export function logging(version: string): void {
  host.log.debug('opened');
  host.log.info('search', { results: 3, more: true, next: null, ids: ['a', 'b'] });
  host.log.warn('slow', { status: 200, since: undefined });
  host.log.error('failed', { what: 'search', nested: { retryAfterSeconds: 3 } });
  host.log.info({ plain: 'object message' });
  host.log.info(42);
  host.log.info();
  const declared: string = host.apiVersion;
  host.log.info(version === declared ? 'same' : 'different');
}

export function errors(status: number, retry: number | undefined): never {
  switch (status) {
    case 401:
      throw host.PluginError('auth-required', 'The store no longer accepts this session');
    case 402:
      throw new host.PluginError('not-entitled', 'Not enough credits');
    case 404:
      throw host.PluginError('not-entitled', 'This title is no longer available', { reason: 'not-found' });
    case 429:
      throw host.PluginError('rate-limited', 'The store is busy', { retryAfterSeconds: retry });
    case 499:
      throw new host.PluginError('rate-limited');
    case 500:
      throw host.PluginError('network', 'The store is unavailable');
    case 498:
      throw host.PluginError('auth-required', undefined, { reason: 'cancelled' });
    case 497:
      throw host.PluginError('network', 'no options', null);
    default:
      throw host.PluginError('plugin-fault', 'Unexpected answer from the store');
  }
}

export function classify(error: unknown): string {
  if (error instanceof host.PluginError) {
    const code = error.code;
    if (code === 'rate-limited') {
      const seconds: number | undefined = error.retryAfterSeconds;
      return `wait ${String(seconds ?? 60)}`;
    }
    if (code === 'network' && error.reason === 'offline') return 'offline';
    if (error.reason === 'sign-in-busy') return 'busy';
    return code;
  }
  return 'other';
}

export async function rethrowOrIgnore(): Promise<void> {
  try {
    await host.storage.set('k', 'v');
  } catch (e) {
    const err = e as PluginError;
    // A host error carries the host's reason; rethrow it unchanged.
    if (err.code === 'plugin-fault' && err.reason === 'storage-quota') return;
    throw e;
  }
}

// Ungranted members exist only as a marker type: probing them at run time is fine.
export function probe(): boolean {
  return typeof host.fetch === 'undefined' || host.auth === undefined;
}

/** A PKCE verifier and S256 challenge (RFC 7636) from host.crypto, in base64url without padding. */
export async function pkce(): Promise<{ verifier: string; challenge: string }> {
  const base64url = (b64: string): string => b64.replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
  const verifier = base64url(await host.crypto.randomBytes(32));
  const challenge = base64url(await host.crypto.sha256(verifier));
  const ofBytes: string = await host.crypto.sha256({ base64: await host.crypto.randomBytes(16) });
  void ofBytes;
  return { verifier, challenge };
}
