// The LibriVox reference plugin. `search` (REF-204; spacing, caps, cache and error mapping in client.ts, REF-205) and
// `getDetails` (REF-206) and `getDownload` (REF-207) are implemented.
// Keep manifest.json, src/golpo-grants.d.ts and this declaration in step.
import { definePlugin } from '@golpo/plugin-sdk';
import { getDetails } from './details.js';
import { getDownload } from './download.js';
import { search } from './search.js';

export default definePlugin(
  {
    apiVersion: '1.0',
    capabilities: ['search', 'source'],
    permissions: {
      network: ['librivox.org', 'archive.org', '*.archive.org', '*.us.archive.org', '*.ca.archive.org'],
      secureStorage: false,
    },
  },
  {
    search,

    getDetails,

    getDownload,
  },
);
