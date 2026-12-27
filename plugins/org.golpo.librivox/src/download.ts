// `getDownload`: pairs the recording's sections with the MP3 files of its archive.org item. The catalogue record
// (feed, `id=`) gives the sections and the item's identifier; `https://archive.org/metadata/<identifier>` gives each
// file's name, format and size. Two requests at most, both through `Client` (cap, status mapping, cache).
//
// A section pairs with the file its `listen_url` names, else with the 64 kbps MP3 whose name carries the section
// number (`..._03_...`). A section with no file makes the whole recording unusable: the plugin never returns a partial
// descriptor. It may not throw `plugin-fault`, so the lasting state "this title cannot be downloaded in full" is
// `not-entitled` (not a fault; the host does not treat it as a transient failure to retry, unlike `network`) with the
// detail in the message. The host requires `sizeBytes` (at least 1) on every file and the size is never invented, so
// a recording with any file of unknown (absent, zero or unparseable) size is `not-entitled` the same way (owner
// decision of 2026-12-15). The archive offers MD5 and SHA-1 only, so `sha256` is omitted, and there is never a
// content key.
import type { DownloadDescriptor, DownloadFile } from '@golpoaudio/plugin-sdk/contracts';
import type { ItemId } from '@golpoaudio/plugin-sdk/entry-points';
import { identifierOf, NOT_FINISHED } from './records.js';
import { chaptersOf, isObject, type Json, notFound, orderedSections, readRecord } from './details.js';
import { Client } from './client.js';
import { usableHost } from './hosts.js';
import { PROVIDER_LABEL, type ProviderId, type ProviderRegistry } from './debrid/provider.js';
import { LINK_LIFETIME_MS, providerLinks } from './debrid/route.js';
import { PROVIDERS } from './debrid/registry.js';

const FEED = 'https://librivox.org/api/feed/audiobooks?format=json&extended=1';
const MAX_FILE_BYTES = 68_719_476_736;

interface ArchiveFile {
  name: string;
  format: string;
  size: number | undefined;
}

function readFiles(answer: { body: string }): ArchiveFile[] | undefined {
  let body: unknown;
  try {
    body = JSON.parse(answer.body);
  } catch {
    return undefined;
  }
  if (!isObject(body) || !Array.isArray(body['files'])) return undefined;
  const files: ArchiveFile[] = [];
  for (const entry of body['files']) {
    if (!isObject(entry) || typeof entry['name'] !== 'string' || entry['name'] === '') continue;
    const raw = entry['size'];
    const size = typeof raw === 'number' ? raw : typeof raw === 'string' && /^[0-9]{1,15}$/.test(raw) ? Number(raw) : undefined;
    files.push({
      name: entry['name'],
      format: typeof entry['format'] === 'string' ? entry['format'] : '',
      size: size !== undefined && Number.isSafeInteger(size) && size >= 1 && size <= MAX_FILE_BYTES ? size : undefined,
    });
  }
  return files;
}

const isMp3 = (file: ArchiveFile): boolean => /\.mp3$/i.test(file.name) && /mp3/i.test(file.format);
const is64 = (file: ArchiveFile): boolean => /^64\s*kbps\s*mp3$/i.test(file.format.trim());

/** The number a file name carries as `_NN_` or `_NN.`, if any. */
const numberIn = (name: string): number | undefined => {
  const match = /[_-](\d{1,4})(?:[_.-])/.exec(name);
  return match?.[1] === undefined ? undefined : Number(match[1]);
};

/** No existing error class says "not finished yet"; `not-entitled` with `not-found` is the nearest (not a fault, no retry on its own). */
export const notFinished = () => new host.PluginError('not-entitled', NOT_FINISHED, { reason: 'not-found' });

function incomplete(detail: string) {
  return new host.PluginError('not-entitled', `incomplete recording: ${detail}`);
}

const KEY_SETTING: Record<ProviderId, string> = { torbox: 'torboxApiKey', premiumize: 'premiumizeApiKey' };
const LABEL = PROVIDER_LABEL;

/** The route setting, read at every call: `direct` (also when unset) or a provider; anything else is refused. */
async function routeOf(): Promise<'direct' | ProviderId> {
  const route = await host.settings.get('downloadRoute');
  if (route === null || route === 'direct') return 'direct';
  if (route === 'torbox' || route === 'premiumize') return route;
  throw new host.PluginError('network', 'the download route setting has an unknown value');
}

/** `getDownload` with the providers it may use: the real ones in `PROVIDERS`, a fake one in the route tests. */
export function makeGetDownload(providers: ProviderRegistry) {
  return async function getDownload(id: ItemId): Promise<DownloadDescriptor> {
    if (!/^[1-9][0-9]{0,15}$/.test(id)) throw notFound();

    // Only the chosen provider's key is read, and only when its route is chosen. No key: no request at all, and never
    // the direct route.
    const route = await routeOf();
    let key = '';
    if (route !== 'direct') {
      const stored = await host.settings.secret(KEY_SETTING[route]);
      if (stored === null || stored === '') throw new host.PluginError('auth-required', `No ${LABEL[route]} API key is set`);
      key = stored;
    }

    const direct = await directDescriptor(id);
    if (route === 'direct') return direct.descriptor;

    const factory = providers[route];
    if (factory === undefined) throw new host.PluginError('network', `${LABEL[route]} is not supported by this build of the plugin`);
    const links = await providerLinks(
      factory(key),
      key,
      direct.identifier,
      direct.descriptor.files.map((f, i) => ({ name: direct.names[i] as string, size: f.sizeBytes })),
    );
    return {
      files: direct.descriptor.files.map((f, i) => ({ url: links[i] as string, sizeBytes: f.sizeBytes, mimeType: f.mimeType })),
      chapters: direct.descriptor.chapters,
      expiresAt: new Date(Date.now() + LINK_LIFETIME_MS).toISOString(),
    };
  };
}

export const getDownload = makeGetDownload(PROVIDERS);

/** The direct route's choice: the archive.org descriptor, the item identifier and each file's archive name. */
async function directDescriptor(id: ItemId): Promise<{ descriptor: DownloadDescriptor; identifier: string; names: string[] }> {

  const client = new Client(); // one per call: the request cap counts per call
  const feed = await client.get(`${FEED}&id=${id}`, (a) => readRecord(a, id) !== 'bad');
  const record = readRecord(feed, id);
  if (record === 'bad') throw new host.PluginError('network', `the catalogue answer (status ${feed.status}) is not a recording`);
  if (record === undefined) throw notFound();

  // An unfinished recording (no archive item yet) says so first, in words the listener can read: the host shows its
  // own text for the code, but the activity log carries this one.
  const identifier = identifierOf(record);
  if (identifier === undefined) throw notFinished();
  const sections = orderedSections(record['sections']);
  const chapters = chaptersOf(record['sections']);
  if (sections === undefined || chapters === undefined) throw incomplete('the catalogue lists no sections');

  const meta = await client.get(`https://archive.org/metadata/${identifier}`, (a) => readFiles(a) !== undefined);
  if (meta.status === 404) throw incomplete('the archive has no such item');
  const files = readFiles(meta);
  if (files === undefined) throw new host.PluginError('network', `the archive answer (status ${meta.status}) is not item metadata`);

  const mp3 = files.filter(isMp3);
  const byName = new Map(mp3.map((f) => [f.name, f]));
  const derived = mp3.filter(is64);
  const used = new Set<string>();
  const out: DownloadFile[] = [];
  const names: string[] = [];
  for (const [index, section] of sections.entries()) {
    const listen = typeof section['listen_url'] === 'string' ? section['listen_url'] : '';
    const named = decodeURIComponent((listen.split(/[?#]/)[0] ?? '').split('/').pop() ?? '');
    let file = byName.get(named);
    if (file === undefined) {
      const raw = Number(section['section_number']);
      const number = Number.isInteger(raw) && raw >= 1 ? raw : index + 1;
      file = derived.find((f) => numberIn(f.name) === number);
    }
    if (file === undefined || used.has(file.name)) throw incomplete(`no audio file for section ${index + 1} in the archive item ${identifier}`);
    used.add(file.name);
    names.push(file.name);
    if (file.size === undefined) throw new host.PluginError('not-entitled', `incomplete recording: the archive lists no known size for ${file.name}`);
    const url = `https://archive.org/download/${identifier}/${encodeURIComponent(file.name)}`;
    if (usableHost(url, 'own-request') === undefined) throw incomplete('a file has no usable address');
    out.push({ url, sizeBytes: file.size, mimeType: 'audio/mpeg' });
  }
  return { descriptor: { files: out, chapters }, identifier, names };
}
