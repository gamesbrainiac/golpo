// Test-only plugin entry (DBR-406): `getDownload` takes a JSON command and runs ONE provider operation of the real
// Premiumize provider through the host's fetch, so a test can drive each method on the fixtures. Keep the declaration
// equal to src/index.ts.
import { definePlugin } from '@golpoaudio/plugin-sdk';
import { getDetails } from '../../src/details.js';
import { premiumizeFactory } from '../../src/debrid/premiumize.js';
import type { ProviderContext } from '../../src/debrid/provider.js';
import { search } from '../../src/search.js';

const ctx: ProviderContext = { fetch: (url, options) => host.fetch(url, options ?? {}) as ReturnType<ProviderContext['fetch']> };

async function run(command: string): Promise<unknown> {
  const c = JSON.parse(command) as { op: string; key?: string; hash?: string; torrent?: string; id?: string; names?: Array<{ name: string; size: number }> };
  const p = premiumizeFactory(c.key ?? 'TEST-KEY');
  switch (c.op) {
    case 'find':
      return (await p.find(ctx, c.hash as string)) ?? null;
    case 'isCached':
      return p.isCached(ctx, c.hash as string);
    case 'add':
      return p.add(ctx, { infoHash: c.hash as string, base64: c.torrent as string }, false);
    case 'status':
      return p.status(ctx, c.id as string);
    case 'readyFlow': {
      const state = await p.status(ctx, c.id as string);
      const files = await p.files(ctx, c.id as string);
      return { state, files, links: await p.links(ctx, c.id as string, files) };
    }
    case 'filesAndLinks': {
      const files = await p.files(ctx, c.id as string);
      return { files, links: await p.links(ctx, c.id as string, files) };
    }
    default:
      throw new Error('unknown op');
  }
}

export default definePlugin(
  {
    apiVersion: '1.4',
    capabilities: ['search', 'source'],
    permissions: {
      network: [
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
      ],
      secureStorage: false,
    },
  },
  { search, getDetails, getDownload: run as never },
);
