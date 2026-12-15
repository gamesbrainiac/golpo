// `getDownload`: pairs the recording's sections with the MP3 files of its archive.org item. The catalogue record
// (feed, `id=`) gives the sections and the item's identifier; `https://archive.org/metadata/<identifier>` gives each
// file's name, format and size. Two requests at most, both through `Client` (spacing, cap, status mapping, cache).
//
// A section pairs with the file its `listen_url` names, else with the 64 kbps MP3 whose name carries the section
// number (`..._03_...`). A section with no file makes the whole recording unusable: the plugin never returns a partial
// descriptor. It may not throw `plugin-fault`, so the lasting state "this title cannot be downloaded in full" is
// `not-entitled` (not a fault; the host does not treat it as a transient failure to retry, unlike `network`) with the
// detail in the message. A file with no usable size is returned without `sizeBytes` and a warning is logged: the
// size is never invented. (The host contract requires `sizeBytes` on every file, so the host will refuse such a
// descriptor; that conflict is the spec's, reported in REF-207.) The archive offers MD5 and SHA-1 only, so `sha256` is
// omitted, and there is never a content key.
import type { DownloadDescriptor, DownloadFile } from '@golpo/plugin-sdk/contracts';
import type { ItemId } from '@golpo/plugin-sdk/entry-points';
import { chaptersOf, isObject, type Json, notFound, orderedSections, readRecord } from './details.js';
import { Client } from './client.js';

const FEED = 'https://librivox.org/api/feed/audiobooks?format=json&extended=1';
const IDENTIFIER = /^[A-Za-z0-9][A-Za-z0-9._-]{0,99}$/;
const MAX_FILE_BYTES = 68_719_476_736;

interface ArchiveFile {
  name: string;
  format: string;
  size: number | undefined;
}

/** The identifier is the last path part of `url_iarchive` (`https://archive.org/details/<identifier>`). */
function identifierOf(record: Json): string | undefined {
  const link = record['url_iarchive'];
  if (typeof link !== 'string') return undefined;
  const last = (link.trim().split(/[?#]/)[0] ?? '').split('/').filter((part) => part !== '').pop();
  return last !== undefined && IDENTIFIER.test(last) ? last : undefined;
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

function incomplete(detail: string) {
  return new host.PluginError('not-entitled', `incomplete recording: ${detail}`);
}

export async function getDownload(id: ItemId): Promise<DownloadDescriptor> {
  if (!/^[1-9][0-9]{0,15}$/.test(id)) throw notFound();

  const client = new Client(); // one per call: the request cap counts per call
  const feed = await client.get(`${FEED}&id=${id}`, (a) => readRecord(a, id) !== 'bad');
  const record = readRecord(feed, id);
  if (record === 'bad') throw new host.PluginError('network', `the catalogue answer (status ${feed.status}) is not a recording`);
  if (record === undefined) throw notFound();

  const sections = orderedSections(record['sections']);
  const chapters = chaptersOf(record['sections']);
  if (sections === undefined || chapters === undefined) throw incomplete('the catalogue lists no sections');
  const identifier = identifierOf(record);
  if (identifier === undefined) throw incomplete('the catalogue names no archive item');

  const meta = await client.get(`https://archive.org/metadata/${identifier}`, (a) => readFiles(a) !== undefined);
  if (meta.status === 404) throw incomplete('the archive has no such item');
  const files = readFiles(meta);
  if (files === undefined) throw new host.PluginError('network', `the archive answer (status ${meta.status}) is not item metadata`);

  const mp3 = files.filter(isMp3);
  const byName = new Map(mp3.map((f) => [f.name, f]));
  const derived = mp3.filter(is64);
  const used = new Set<string>();
  const out: DownloadFile[] = [];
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
    const entry: DownloadFile = { url: `https://archive.org/download/${identifier}/${encodeURIComponent(file.name)}`, mimeType: 'audio/mpeg' } as DownloadFile;
    if (file.size === undefined) host.log.warn(`the archive lists no size for ${file.name}; sizeBytes is left out`);
    else entry.sizeBytes = file.size;
    out.push(entry);
  }
  return { files: out, chapters };
}
