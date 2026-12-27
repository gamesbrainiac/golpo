// The one function that decides which host the plugin may use (owner decision of 2026-12-27, design D11), and that nothing
// in the plugin goes around it.
import { readdirSync, readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { fetchListed, NETWORK_HOSTS, usableHost } from '../src/hosts.js';
import { DomainAllowlist } from '../../../packages/plugin_sdk/dist/manifest/allowlist.js';

const DIR = resolve(dirname(fileURLToPath(import.meta.url)), '..');

/** An address of every named entry, and the public hosts that no entry names. */
const NAMED = NETWORK_HOSTS.filter((h) => h !== '*').map((h) => h.replace('*.', 'one.'));
const UNNAMED = ['x7.cdn-of-the-day.net', 'nexus-7.xyz.tb-cdn.st', 'store.tb-cdn.earth', 'tb-cdn.st', 'a.b.energycdn.com', 'evil-archive.org', 'archive.org.example.net', 'premiumize.me'];

/** Never usable, whatever the address is for. */
const REFUSED: Array<[why: string, url: string]> = [
  ['plain http', 'http://archive.org/f'],
  ['another scheme', 'ftp://archive.org/f'],
  ['another port', 'https://archive.org:8443/f'],
  ['port 80', 'https://archive.org:80/f'],
  ['a user', 'https://user@archive.org/f'],
  ['a user and password', 'https://user:pw@archive.org/f'],
  ['a user that looks like a host', 'https://archive.org:443@evil.example/f'],
  ['a backslash', 'https://archive.org\\@evil.example/f'],
  ['a backslash later on', 'https://archive.org/a\\b'],
  ['a space', 'https://archive.org/a b'],
  ['a line break', 'https://archive.org/a\nb'],
  ['a space before', ' https://archive.org/f'],
  ['a percent-encoded host', 'https://archive%2Eorg/f'],
  ['a name outside ASCII', 'https://b\u00fccher.example/f'],
  ['one label', 'https://printer/f'],
  ['localhost', 'https://localhost/f'],
  ['a .local name', 'https://nas.local/f'],
  ['a .lan name', 'https://router.lan/f'],
  ['a .internal name', 'https://metadata.google.internal/f'],
  ['a .test name', 'https://store.test/f'],
  ['an IPv4 address', 'https://192.168.1.1/f'],
  ['a public IPv4 address', 'https://93.184.216.34/f'],
  ['a hexadecimal address', 'https://0x7f000001/f'],
  ['an address with a hexadecimal end', 'https://127.0.0.0x1/f'],
  ['a decimal address', 'https://2130706433/f'],
  ['an IPv6 address', 'https://[::1]/f'],
  ['an empty label', 'https://a..example/f'],
  ['a label that starts with a hyphen', 'https://-a.example/f'],
  ['a label over 63 characters', `https://${'a'.repeat(64)}.example/f`],
  ['a name over 253 characters', `https://${'abcdefgh.'.repeat(29)}example/f`],
  ['no host', 'https:///f'],
  ['no address', ''],
];

describe('usableHost', () => {
  it.each(NAMED)('a named host serves both uses: %s', (name) => {
    expect(usableHost(`https://${name}/f?x=1`, 'own-request')).toBe(name);
    expect(usableHost(`https://${name.toUpperCase()}:443/f`, 'handed-out-link')).toBe(name);
  });

  it.each(UNNAMED)('a public host that is not named serves only a link a provider handed out: %s', (name) => {
    expect(usableHost(`https://${name}/dl?token=TEST-KEY`, 'own-request')).toBeUndefined();
    expect(usableHost(`https://${name}/dl?token=TEST-KEY`, 'handed-out-link')).toBe(name);
  });

  it.each(REFUSED)('refuses %s for both uses', (_why, url) => {
    expect(usableHost(url, 'own-request')).toBeUndefined();
    expect(usableHost(url, 'handed-out-link')).toBeUndefined();
  });

  it('accepts no address that the app would refuse: a refused link in a descriptor counts as a plugin fault', () => {
    const any = DomainAllowlist.parse(['*'], true);
    for (const name of [...NAMED, ...UNNAMED]) expect(any.allowsUrl(`https://${name}/f`), name).toBe(true);
    for (const last of ['alt', 'arpa', 'corp', 'home', 'internal', 'intranet', 'invalid', 'lan', 'local', 'localdomain', 'localhost', 'onion', 'test', 'com', 'example']) {
      const url = `https://a.${last}/f`;
      expect(usableHost(url, 'handed-out-link') !== undefined, url).toBe(any.allowsUrl(url));
    }
  });
});

describe('fetchListed', () => {
  afterEach(() => vi.unstubAllGlobals());

  /** A `host` whose fetch answers from `finalUrl` (what a redirect led to). */
  function stub(finalUrl?: string) {
    const fetch = vi.fn((url: string) => Promise.resolve({ status: 200, headers: {}, url: finalUrl ?? url, body: 'answer' }));
    class PluginError extends Error {
      constructor(readonly code: string, message: string) {
        super(message);
      }
    }
    vi.stubGlobal('host', { fetch, PluginError });
    return fetch;
  }

  it('passes a request to a named host on unchanged', async () => {
    const fetch = stub();
    const options = { headers: { authorization: 'Bearer TEST-KEY' } };
    expect((await fetchListed('https://api.torbox.app/v1', options)).body).toBe('answer');
    expect(fetch.mock.calls).toEqual([['https://api.torbox.app/v1', options]]);
  });

  it('sends nothing to any other host, and names no address in the error', async () => {
    const fetch = stub();
    for (const name of UNNAMED) {
      await expect(fetchListed(`https://${name}/f?token=TEST-KEY`, {})).rejects.toMatchObject({ code: 'network', message: 'a request to a server that the plugin does not use was stopped' });
    }
    expect(fetch).not.toHaveBeenCalled();
  });

  it('does not use an answer that a redirect fetched from another host', async () => {
    stub('https://x7.cdn-of-the-day.net/page');
    await expect(fetchListed('https://librivox.org/api/feed/audiobooks', {})).rejects.toMatchObject({ code: 'network' });
    stub('https://ia800.us.archive.org/metadata');
    expect((await fetchListed('https://archive.org/metadata/x', {})).status).toBe(200);
  });
});

describe('nothing goes around it', () => {
  const sources = (readdirSync(join(DIR, 'src'), { recursive: true }) as string[]).filter((f) => f.endsWith('.ts')).map((f) => [f, readFileSync(join(DIR, 'src', f), 'utf8').replace(/^\s*(\/\/|\*|\/\*).*$/gm, '')] as const);
  const filesWith = (what: RegExp) => sources.filter(([, text]) => what.test(text)).map(([f]) => f);

  it('hosts.ts holds the only host.fetch', () => {
    expect(filesWith(/\bhost\s*(\.|\?\.|\[)\s*['"]?fetch\b/)).toEqual(['hosts.ts']);
    expect(filesWith(/\{[^}]*\bfetch\b[^}]*\}\s*=\s*host\b|globalThis|=\s*host\s*[;,]/)).toEqual([]);
  });

  it('only the check of a provider\'s links uses the wider rule, once', () => {
    expect(filesWith(/'handed-out-link'/).sort()).toEqual([join('debrid', 'route.ts'), 'hosts.ts']);
    const route = sources.find(([f]) => f === join('debrid', 'route.ts'))?.[1] ?? '';
    expect(route.match(/'handed-out-link'/g)).toHaveLength(1);
    expect(route).toMatch(/usableHost\(link, 'handed-out-link'\)/);
  });
});
