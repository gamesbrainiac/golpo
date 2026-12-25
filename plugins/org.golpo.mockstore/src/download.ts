// getDownload of the mock store plugin: maps the store's licence of an owned title to the host's download
// descriptor. The plugin never downloads or decrypts file bytes: it only reads the licence (and the public title
// for chapter titles) and hands the host URLs, digests, the key and the IVs.
//
// Freshness: EVERY call asks the store for a current licence (GET /v1/titles/<id>/licence?quality=<q>). Nothing of a
// licence (URLs, key, IVs, expiry) is cached in host.storage, secure storage or module state, so a call after
// `expiresAt` returns new signed URLs (the key and IVs stay the same: they belong to the purchase), and the host,
// which asks again when `expiresAt` is within 60 seconds, always gets URLs that work.
//
// Logging: this module writes no log at all. The key, the IVs, tokens and the signed query strings of the file URLs
// are never put in an error message either; messages name fields and statuses only.
//
// Error mapping (owner decision of 2026-12-15: a plugin sets only the reasons cancelled and not-found and never
// throws plugin-fault):
//   signed out                                          auth-required (no request)
//   licence 403 not-entitled                            not-entitled, no reason (the host offers acquisition)
//   licence 404 (unknown title)                         not-entitled, reason not-found
//   a file whose size the licence does not give         not-entitled, no reason (the host requires sizeBytes)
//   429                                                 rate-limited with retryAfterSeconds
//   5xx, other statuses, unreadable or incomplete licence  network, no reason
import { query, signedIn } from './availability.js';
import { STORE_ORIGIN } from './keys.js';
import { marketplace, quality } from './settings.js';
import { throwOnFault, unusable } from './status.js';
import { authorisedFetch } from './tokens.js';
import type { Chapter, DownloadDescriptor } from '@golpoaudio/plugin-sdk';

const ALPHABET = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
const MAX_FILE_BYTES = 68719476736;

/** True when `value` is canonical standard base64 (with padding) of exactly `bytes` bytes. */
function isBase64Of(value: unknown, bytes: number): value is string {
  if (typeof value !== 'string' || value.length !== Math.ceil(bytes / 3) * 4 || !/^[A-Za-z0-9+/]+={0,2}$/.test(value)) return false;
  const pad = (3 - (bytes % 3)) % 3;
  if (!value.endsWith('='.repeat(pad)) || (pad < 2 && value.endsWith('=='))) return false;
  if (pad === 0) return true;
  const last = ALPHABET.indexOf(value[value.length - pad - 1]!);
  return last >= 0 && last % (pad === 1 ? 4 : 16) === 0; // the unused bits of the last character are zero
}

interface LicenceFile {
  chapterIndex?: unknown;
  url?: unknown;
  mimeType?: unknown;
  sizeBytes?: unknown;
  sha256?: unknown;
  iv?: unknown;
}

const incomplete = (what: string): Error => new host.PluginError('network', 'The licence from the store is unusable: ' + what);

/** An absolute https URL on the store's host from the licence's address (a path from the root, or already absolute). */
function fileUrl(raw: unknown): string {
  if (typeof raw !== 'string' || raw === '') throw incomplete('a file has no address');
  const url = raw.startsWith('/') && !raw.startsWith('//') ? STORE_ORIGIN + raw : raw;
  if (!url.startsWith(STORE_ORIGIN + '/')) throw incomplete('a file address is not on the store');
  return url;
}

function mapFiles(raw: unknown): { files: NonNullable<DownloadDescriptor['files']>; sizeMissing: boolean } {
  if (!Array.isArray(raw) || raw.length === 0 || raw.length > 1000) throw incomplete('no files');
  const items = raw as LicenceFile[];
  if (items.some((f) => f === null || typeof f !== 'object')) throw incomplete('a file entry is not an object');
  const ordered = items.every((f) => typeof f.chapterIndex === 'number') ? [...items].sort((a, b) => (a.chapterIndex as number) - (b.chapterIndex as number)) : items;
  let sizeMissing = false;
  const files = ordered.map((f) => {
    const size = f.sizeBytes;
    if (typeof size !== 'number' || !Number.isInteger(size) || size < 1 || size > MAX_FILE_BYTES) sizeMissing = true;
    if (typeof f.mimeType !== 'string' || !/^[a-z0-9.+-]+\/[a-z0-9.+-]+$/.test(f.mimeType)) throw incomplete('a file has no usable type');
    if (!isBase64Of(f.iv, 16)) throw incomplete('a file has no usable IV');
    const file: NonNullable<DownloadDescriptor['files']>[number] = { url: fileUrl(f.url), sizeBytes: sizeMissing ? 0 : (size as number), mimeType: f.mimeType, iv: f.iv };
    if (f.sha256 !== undefined && f.sha256 !== null) {
      if (typeof f.sha256 !== 'string' || !/^[0-9a-fA-F]{64}$/.test(f.sha256)) throw incomplete('a file digest is malformed');
      file.sha256 = f.sha256.toLowerCase();
    }
    return file;
  });
  if (new Set(files.map((f) => f.url)).size !== files.length) throw incomplete('two files share an address');
  return { files, sizeMissing };
}

/** Chapter titles and durations from the public title, matched to the files by position; generic titles otherwise. */
async function chaptersFor(id: string, count: number): Promise<Chapter[]> {
  const answer = await host.fetch(STORE_ORIGIN + '/v1/titles/' + encodeURIComponent(id) + '?' + query({ marketplace: await marketplace() }), {
    method: 'GET',
    responseType: 'json',
  });
  const generic = (): Chapter[] => Array.from({ length: count }, (_, i) => ({ title: 'Chapter ' + (i + 1) }));
  if (answer.status === 404) return generic(); // owned but not on sale in this marketplace: the files are still the book
  throwOnFault(answer, 'the title request');
  const list = (answer.body as { chapters?: unknown } | null)?.chapters;
  if (answer.status !== 200 || !Array.isArray(list) || list.length !== count) return generic();
  return list.map((c, i): Chapter => {
    const item = c as { title?: unknown; durationSeconds?: unknown } | null;
    const title = typeof item?.title === 'string' && item.title !== '' ? item.title : 'Chapter ' + (i + 1);
    const seconds = item?.durationSeconds;
    return typeof seconds === 'number' && Number.isInteger(seconds) && seconds >= 0 ? { title, durationSeconds: seconds } : { title };
  });
}

export async function getDownload(id: string): Promise<DownloadDescriptor> {
  if (!(await signedIn())) throw new host.PluginError('auth-required', 'Signed out: sign in again');

  const answer = await authorisedFetch(STORE_ORIGIN + '/v1/titles/' + encodeURIComponent(id) + '/licence?' + query({ quality: await quality() }), {
    method: 'GET',
    responseType: 'json',
  });
  if (answer.status === 403) throw new host.PluginError('not-entitled', 'The account does not own this title');
  if (answer.status === 404) throw new host.PluginError('not-entitled', 'The store has no such title', { reason: 'not-found' });
  throwOnFault(answer, 'the licence request');
  const licence = answer.body as { scheme?: unknown; key?: unknown; perFile?: unknown; expiresAt?: unknown; files?: unknown } | null;
  if (answer.status !== 200 || licence === null || typeof licence !== 'object') throw unusable(answer, 'the licence request');

  if (licence.scheme !== 'aes-256-ctr' || licence.perFile !== true) throw incomplete('an unsupported scheme');
  if (!isBase64Of(licence.key, 32)) throw incomplete('no usable key');
  if (typeof licence.expiresAt !== 'string' || Number.isNaN(Date.parse(licence.expiresAt))) throw incomplete('no usable expiry');
  const { files, sizeMissing } = mapFiles(licence.files);
  if (sizeMissing) throw new host.PluginError('not-entitled', 'The store gave no size for a file of this title, so it cannot be downloaded');

  return {
    files,
    chapters: await chaptersFor(id, files.length),
    contentKey: { scheme: 'aes-256-ctr', key: licence.key, perFile: true },
    expiresAt: licence.expiresAt,
  };
}
