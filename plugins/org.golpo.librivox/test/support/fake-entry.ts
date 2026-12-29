// Test-only plugin entry: the real entry points, except that `getDownload` knows a fake TorBox provider (DBR-404).
// Keep the declaration equal to src/index.ts.
import { definePlugin } from '@golpoaudio/plugin-sdk';
import { getDetails } from '../../src/details.js';
import { makeGetDownload } from '../../src/download.js';
import { search } from '../../src/search.js';
import { fakeFactory } from './fake-provider.js';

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
  { search, getDetails, getDownload: makeGetDownload({ torbox: fakeFactory, premiumize: fakeFactory }) },
);
