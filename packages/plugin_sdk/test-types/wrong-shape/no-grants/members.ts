// A plugin whose manifest grants nothing extra: ungranted members, members that do not exist in host
// API 1.0, read-only members, and values that are not JSON.
import type { PluginError } from '@golpoaudio/plugin-sdk';

export async function ungranted(): Promise<void> {
  // @wrong: network domain
  await host.fetch('https://api.example.org/v1/search');
  // @wrong: permissions.secureStorage
  await host.secureStorage.get('accessToken');
  // @wrong: permissions.secureStorage
  await host.secureStorage.set('accessToken', 'secret');
  // @wrong: account capability
  await host.auth.openSignIn({ url: 'https://login.example.org/' });
  // @wrong: account capability
  const redirect = host.auth.callbackUrl;
  void redirect;
}

export async function notInThisApi(): Promise<void> {
  // @wrong: Property 'clear' does not exist
  await host.storage.clear();
  // @wrong: Property 'has' does not exist
  await host.storage.has('k');
  // @wrong: Property 'set' does not exist
  await host.settings.set('region', 'us');
  // @wrong: Property 'onChange' does not exist
  host.settings.onChange(() => undefined);
  // @wrong: Property 'trace' does not exist
  host.log.trace('too chatty');
  // @wrong: Property 'seed' does not exist
  host.crypto.seed(42);
  // @wrong: Property 'getRandomValues' does not exist
  host.crypto.getRandomValues(new Uint8Array(16));
  // @wrong: Property 'sleep' does not exist
  await host.sleep(10);
  // @wrong: Property 'pluginId' does not exist
  host.log.info(host.pluginId);
  // @wrong: Property 'keys' does not exist
  await host.settings.keys();
}

export function readOnly(): void {
  // @wrong: read-only property
  host.apiVersion = '1.1';
  // @wrong: read-only property
  host.storage = host.storage;
  // @wrong: read-only property
  host.log.info = host.log.debug;
  // @wrong: read-only property
  host.PluginError = host.PluginError;
  // @wrong: read-only property
  host.log = host.log;
}

export async function notJson(): Promise<void> {
  // @wrong: Date
  await host.storage.set('when', new Date());
  // @wrong: Map
  await host.storage.set('map', new Map<string, string>());
  // @wrong: Set
  await host.storage.set('set', new Set<number>());
  // @wrong: not assignable
  await host.storage.set('fn', () => 1);
  // @wrong: 'undefined' is not assignable
  await host.storage.set('nothing', undefined);
  // @wrong: not assignable to parameter of type 'JsonValue'
  await host.storage.set('big', 10n);
  // @wrong: symbol
  await host.storage.set('sym', Symbol('x'));
  // @wrong: Date
  await host.storage.set('nested', { when: new Date() });
  // @wrong: Date
  await host.storage.set('list', [1, new Date()]);
  // @wrong: not assignable
  await host.storage.set('hole', [1, undefined]);
  // @wrong: Date
  host.log.info('at', { at: new Date() });
  // @wrong: Error
  host.log.error(new Error('not JSON'));
}

export async function wrongCrypto(): Promise<void> {
  // @wrong: not assignable to parameter of type 'number'
  await host.crypto.randomBytes('16');
  // @wrong: Expected 1 arguments
  await host.crypto.randomBytes(16, 'seed');
  // @wrong: not assignable to parameter of type 'CryptoData'
  await host.crypto.sha256(new Uint8Array(4));
  // @wrong: not assignable to type 'Uint8Array
  const bytes: Uint8Array = await host.crypto.randomBytes(16);
  void bytes;
  // @wrong: read-only property
  host.crypto = host.crypto;
}

export async function wrongArguments(): Promise<void> {
  // @wrong: Expected 1 arguments, but got 0
  await host.storage.get();
  // @wrong: number
  await host.storage.get(1);
  // @wrong: Expected 2 arguments, but got 1
  await host.storage.set('k');
  // @wrong: Expected 1 arguments, but got 2
  await host.storage.remove('a', 'b');
  // @wrong: Expected 0 arguments, but got 1
  await host.storage.keys('a');
  // @wrong: number
  await host.settings.get(7);
  // @wrong: Expected 1 arguments, but got 0
  await host.settings.get();
  // @wrong: Expected 0 arguments, but got 1
  await host.settings.all('region');
  // @wrong: 'string' is not assignable
  host.log.info('a', 'b');
  // @wrong: not assignable
  host.log.info('a', ['x']);
  // @wrong: Expected 0-2 arguments, but got 3
  host.log.info('a', {}, {});
}

export async function wrongResults(): Promise<void> {
  // @wrong: not assignable to type 'number'
  const keys: number = await host.storage.keys();
  // @wrong: 'string' is not assignable to type 'number'
  const version: number = host.apiVersion;
  // @wrong: not assignable to type 'string'
  const region: string = await host.settings.get('region');
  // @wrong: not assignable to type 'string'
  const setting: string = (await host.settings.all())['region'] ?? null;
  // @wrong: Property 'then' does not exist
  host.log.info('x').then(() => undefined);
  void keys;
  void version;
  void region;
  void setting;
}

export function errors(): void {
  // @wrong: "oops"
  throw host.PluginError('oops', 'unknown code');
  // @wrong: "oops"
  throw new host.PluginError('oops');
}

export function errorReasons(): void {
  // @wrong: not assignable
  throw host.PluginError('auth-required', 'm', { reason: 'not-found' });
  // @wrong: not assignable
  throw host.PluginError('not-entitled', 'm', { reason: 'cancelled' });
  // @wrong: not assignable
  throw host.PluginError('network', 'm', { reason: 'offline' });
  // @wrong: not assignable
  throw host.PluginError('rate-limited', 'm', { reason: 'back-off' });
  // @wrong: not assignable
  throw host.PluginError('plugin-fault', 'm', { reason: 'invalid-output' });
  // @wrong: not assignable
  throw host.PluginError('auth-required', 'm', { reason: 'made-up' });
  // @wrong: not assignable
  throw host.PluginError('network', 'm', { retryAfterSeconds: 5 });
  // @wrong: not assignable
  throw host.PluginError('rate-limited', 'm', { retryAfterSeconds: '5' });
  // @wrong: No overload matches this call
  throw host.PluginError('not-entitled', 'm', { reasn: 'not-found' });
}

export function errorArguments(): void {
  // @wrong: Expected 1-3 arguments, but got 0
  throw host.PluginError();
  // @wrong: No overload matches this call
  throw host.PluginError('network', 500);
  // @wrong: Expected 1-3 arguments, but got 4
  throw host.PluginError('network', 'm', null, 'extra');
  // @wrong: not assignable
  throw host.PluginError('network', 'm', 'offline');
}

export function errorFields(error: PluginError): void {
  // @wrong: read-only property
  error.code = 'network';
  // @wrong: read-only property
  error.reason = 'offline';
  // @wrong: not assignable
  const reason: 'nope' = error.reason;
  // @wrong: no overlap
  if (error.code === 'bogus') void 0;
  // @wrong: no overlap
  if (error.reason === 'made-up') void reason;
  // @wrong: Property 'status' does not exist
  void error.status;
}
