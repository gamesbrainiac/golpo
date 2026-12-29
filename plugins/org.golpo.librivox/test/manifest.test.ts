// The manifest and src/index.ts must declare the same API version, capabilities and network list
// (definePlugin checks this at run time; this test names the difference), and the manifest declares
// the three settings of the download-route spec (DBR-403). The task agent reads no secret here.
import { readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';
import { PROVIDER_LABEL } from '../src/debrid/provider.js';

const DIR = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const manifest = JSON.parse(readFileSync(join(DIR, 'manifest.json'), 'utf8')) as {
  version: string;
  apiVersion: string;
  capabilities: string[];
  permissions: { network: string[] };
  settings: { key: string; label: string; type: string; default: string; options?: { value: string; label: string }[] }[];
};
const source = readFileSync(join(DIR, 'src/index.ts'), 'utf8');

function listAfter(name: string): string[] {
  const m = new RegExp(`${name}: \\[([^\\]]*)\\]`).exec(source);
  expect(m).not.toBeNull();
  return [...(m?.[1] ?? '').matchAll(/'([^']+)'/g)].map((x) => x[1] ?? '');
}

describe('manifest and index.ts agree', () => {
  it('declare API 1.4 and version 0.2.10', () => {
    expect(manifest.apiVersion).toBe('1.4');
    expect(source).toContain("apiVersion: '1.4'");
    expect(manifest.version).toBe('0.2.10');
  });

  it('list the same network hosts, in the same order', () => {
    expect(listAfter('network')).toEqual(manifest.permissions.network);
  });

  it('list the same capabilities', () => {
    expect(listAfter('capabilities')).toEqual(manifest.capabilities);
  });

  it('ask for any public website, for the links the providers hand out, and still name every host the plugin uses itself', () => {
    expect(manifest.permissions.network.at(-1)).toBe('*');
    expect(manifest.permissions.network.filter((h) => h === '*')).toHaveLength(1);
    for (const host of manifest.permissions.network) {
      expect(host).not.toBe('*.tb-cdn.st');
      expect(host).not.toBe('*.premiumize.me');
      expect(host).not.toBe('*.torbox.app');
    }
    expect(manifest.permissions.network).toEqual(
      expect.arrayContaining(['api.torbox.app', 'www.premiumize.me', '*.energycdn.com', '*.weur.tb-cdn.st']),
    );
  });
});

describe('settings', () => {
  it('are the route and the two secret keys, in order', () => {
    expect(manifest.settings).toEqual([
      {
        key: 'downloadRoute',
        label: 'Download from',
        type: 'enum',
        default: 'direct',
        options: [
          { value: 'direct', label: 'LibriVox (archive.org)' },
          { value: 'torbox', label: 'TorBox' },
          { value: 'premiumize', label: 'Premiumize' },
        ],
      },
      { key: 'torboxApiKey', label: 'TorBox API key', type: 'secret', default: '' },
      { key: 'premiumizeApiKey', label: 'Premiumize API key', type: 'secret', default: '' },
    ]);
  });
});

describe('the route labels the plugin sends as `preparing.provider`', () => {
  // The host keeps the provider only when it equals an option label of a declared enum setting, so the one constant the
  // plugin sends (PROVIDER_LABEL, used by the route and both providers) must be the manifest's own words.
  const route = manifest.settings.find((s) => s.key === 'downloadRoute');
  it('equal the labels of the downloadRoute options torbox and premiumize', () => {
    expect(PROVIDER_LABEL.torbox).toBe(route?.options?.find((o) => o.value === 'torbox')?.label);
    expect(PROVIDER_LABEL.premiumize).toBe(route?.options?.find((o) => o.value === 'premiumize')?.label);
    expect(PROVIDER_LABEL).toEqual({ torbox: 'TorBox', premiumize: 'Premiumize' });
  });
});
