// The worked example of the source guide: a source plugin for a sample store whose files are encrypted. It maps the
// store's licence of an owned title to the host's download descriptor. It never downloads or decrypts a file.
import { definePlugin } from '@golpoaudio/plugin-sdk';
import type { Chapter, DownloadDescriptor, DownloadFile } from '@golpoaudio/plugin-sdk';

const SHOP = 'https://shop.example.org';
const CDN = 'https://cdn.example.org/';
const MAX_FILES = 1000;
const MAX_FILE_BYTES = 68_719_476_736;

// Canonical standard base64 of 32 bytes (the key) and of 16 bytes (an IV): 43 or 22 characters, then padding.
const KEY_TEXT = /^[A-Za-z0-9+/]{43}=$/;
const IV_TEXT = /^[A-Za-z0-9+/]{22}==$/;

/** The shape of the store's licence. Its field names are the store's own, not the host's. */
interface Licence {
  scheme?: unknown;
  key?: unknown;
  expires?: unknown;
  files?: unknown;
}

interface LicenceFile {
  url?: unknown;
  type?: unknown;
  bytes?: unknown;
  digest?: unknown;
  iv?: unknown;
  title?: unknown;
  seconds?: unknown;
}

/** A licence the plugin cannot use. It is a `network` failure: the host retries it later. The message names fields only. */
const unusable = (what: string): Error => host.PluginError('network', `the licence from the store is unusable: ${what}`);

function mapFile(entry: LicenceFile): DownloadFile {
  // The host needs a size from 1 byte. A file without one makes the whole title undownloadable, so it is not-entitled.
  const size = entry.bytes;
  if (typeof size !== 'number' || !Number.isInteger(size) || size < 1 || size > MAX_FILE_BYTES) {
    throw host.PluginError('not-entitled', 'the store gave no size for a file of this title, so it cannot be downloaded');
  }
  if (typeof entry.url !== 'string' || !entry.url.startsWith(CDN)) throw unusable('a file address is not on the file host');
  if (typeof entry.type !== 'string' || !/^[a-z0-9.+-]+\/[a-z0-9.+-]+$/.test(entry.type)) throw unusable('a file has no usable type');
  if (typeof entry.iv !== 'string' || !IV_TEXT.test(entry.iv)) throw unusable('a file has no usable IV');
  const file: DownloadFile = { url: entry.url, sizeBytes: size, mimeType: entry.type, iv: entry.iv };
  // The digest is optional. Pass it on only when the store gives one, in the form the host reads.
  if (entry.digest !== undefined && entry.digest !== null) {
    if (typeof entry.digest !== 'string' || !/^[0-9a-fA-F]{64}$/.test(entry.digest)) throw unusable('a file digest is malformed');
    file.sha256 = entry.digest.toLowerCase();
  }
  return file;
}

function chaptersOf(entries: readonly LicenceFile[]): Chapter[] | undefined {
  const chapters: Chapter[] = [];
  for (const entry of entries) {
    if (typeof entry.title !== 'string' || entry.title === '') return undefined;
    const seconds = entry.seconds;
    chapters.push(typeof seconds === 'number' && Number.isInteger(seconds) && seconds >= 0 ? { title: entry.title, durationSeconds: seconds } : { title: entry.title });
  }
  return chapters;
}

export default definePlugin(
  {
    apiVersion: '1.0',
    capabilities: ['source'],
    permissions: { network: ['shop.example.org', 'cdn.example.org'], secureStorage: false },
  },
  {
    async getDownload(id): Promise<DownloadDescriptor> {
      if (!/^[A-Za-z0-9_-]{1,64}$/.test(id)) throw host.PluginError('not-entitled', 'the store has no such title', { reason: 'not-found' });

      // Every call asks the store for a current licence. Nothing of it is cached: the signed addresses expire, and a
      // call after `expiresAt` must return new ones.
      const answer = await host.fetch(`${SHOP}/api/titles/${encodeURIComponent(id)}/licence`, { responseType: 'text' });
      if (answer.status === 403) throw host.PluginError('not-entitled', 'the account does not own this title');
      if (answer.status === 404) throw host.PluginError('not-entitled', 'the store has no such title', { reason: 'not-found' });
      if (answer.status === 429) {
        const seconds = Number(answer.headers['retry-after']);
        throw host.PluginError('rate-limited', 'the store is busy', { retryAfterSeconds: Number.isFinite(seconds) ? seconds : 60 });
      }
      if (answer.status !== 200) throw host.PluginError('network', `the store answered HTTP ${answer.status} to the licence request`);

      let licence: Licence;
      try {
        licence = JSON.parse(answer.body) as Licence;
      } catch {
        throw unusable('the answer is not JSON');
      }
      if (typeof licence !== 'object' || licence === null) throw unusable('the answer is not an object');

      // The content key. The scheme decides the lengths: aes-256-ctr has a 32-byte key and a 16-byte IV for each file.
      if (licence.scheme !== 'aes-256-ctr') throw unusable('an unsupported scheme');
      if (typeof licence.key !== 'string' || !KEY_TEXT.test(licence.key)) throw unusable('no usable key');
      if (typeof licence.expires !== 'string' || Number.isNaN(Date.parse(licence.expires))) throw unusable('no usable expiry');
      if (!Array.isArray(licence.files) || licence.files.length === 0 || licence.files.length > MAX_FILES) throw unusable('no files');
      const entries = licence.files as LicenceFile[];
      if (entries.some((entry) => typeof entry !== 'object' || entry === null)) throw unusable('a file entry is not an object');

      const files = entries.map(mapFile);
      if (new Set(files.map((file) => file.url)).size !== files.length) throw unusable('two files share an address');

      const chapters = chaptersOf(entries);
      return {
        files,
        // Chapters are optional, and the host drops a bad list without failing the descriptor. Leave them out when unsure.
        ...(chapters === undefined ? {} : { chapters }),
        contentKey: { scheme: 'aes-256-ctr', key: licence.key, perFile: true },
        expiresAt: new Date(licence.expires).toISOString(),
      };
    },
  },
);
