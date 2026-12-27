// Test-only plugin entry (DBR-407): the real entry points, except that the TorBox route uses the DELIBERATELY LEAKING
// provider of test/support/leaky-provider.ts, for the negative controls of test/no-secrets.test.ts.
// Keep the declaration equal to src/index.ts.
import { definePlugin } from '@golpoaudio/plugin-sdk';
import { getDetails } from '../../src/details.js';
import { makeGetDownload } from '../../src/download.js';
import { search } from '../../src/search.js';
import { leakyFactory } from './leaky-provider.js';

export default definePlugin(
  {
    apiVersion: '1.3',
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
  { search, getDetails, getDownload: makeGetDownload({ torbox: leakyFactory }) },
);
