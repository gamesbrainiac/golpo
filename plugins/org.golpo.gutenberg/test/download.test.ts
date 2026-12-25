// getTextDownload over the frozen index (design D13, task 4.9), in the SDK harness, offline.
import { readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeAll, describe, expect, it } from 'vitest';
import { bundlePlugin, type HarnessEngine, MockHost, PluginFault } from '@golpoaudio/plugin-sdk';
import { CONTACT } from '../src/contact';
import { PLUGIN_VERSION } from '../src/download';

const DIR = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const MANIFEST = JSON.parse(readFileSync(join(DIR, 'manifest.json'), 'utf8'));
const FILE = /^https:\/\/www\.gutenberg\.org\/ebooks\/[1-9][0-9]*\.(epub3\.images|epub\.noimages|kindle\.images|txt\.utf-8)$/;

let bundle: string;
beforeAll(async () => {
  const built = await bundlePlugin({ projectDir: DIR, entry: join(DIR, 'src/index.ts') });
  expect(built.problems).toEqual([]);
  bundle = built.code ?? '';
});

const open: HarnessEngine[] = [];
afterEach(async () => {
  for (const engine of open.splice(0)) await engine.dispose();
});

async function start(settings: Record<string, string | boolean> = {}) {
  const host = new MockHost({ manifest: MANIFEST });
  for (const [k, v] of Object.entries(settings)) host.settings.setValue(k, v);
  const engine = await host.load(bundle, { entryPoints: ['searchTexts', 'getTextDownload'] });
  open.push(engine);
  const download = (id: string, format: string) => engine.call('getTextDownload', [id, format]) as Promise<Record<string, any>>;
  return { host, download };
}

const noRequestOrStorage = (host: MockHost) =>
  host.calls.filter((c) => c.member === 'fetch' || c.member.startsWith('storage.') || c.member.startsWith('secureStorage.'));

describe('getTextDownload on the frozen index', () => {
  it('returns one file for each format with no size, checksum or content key, and no request', async () => {
    const { host, download } = await start();
    const urls: Record<string, string> = {};
    for (const format of ['epub', 'mobi', 'txt']) {
      const d = await download('345', format);
      expect(d.format).toBe(format);
      expect(Object.keys(d).sort()).toEqual(['file', 'format']);
      expect(Object.keys(d.file).sort()).toEqual(['headers', 'url']);
      expect(d.file.url).toMatch(FILE);
      urls[format] = d.file.url;
    }
    expect(urls).toEqual({
      epub: 'https://www.gutenberg.org/ebooks/345.epub3.images',
      mobi: 'https://www.gutenberg.org/ebooks/345.kindle.images',
      txt: 'https://www.gutenberg.org/ebooks/345.txt.utf-8',
    });
    expect(noRequestOrStorage(host)).toEqual([]);
  });

  it('points epub at the variant without images when the setting is on', async () => {
    const { download } = await start({ epubImages: true });
    expect((await download('345', 'epub')).file.url).toBe('https://www.gutenberg.org/ebooks/345.epub.noimages');
    expect((await download('345', 'mobi')).file.url).toBe('https://www.gutenberg.org/ebooks/345.kindle.images');
  });

  it('identifies itself with the plugin version and the contact', async () => {
    const { download } = await start();
    const ua = (await download('345', 'txt')).file.headers['User-Agent'];
    expect(ua).toBe(`Golpo/${MANIFEST.version} (plugin org.golpo.gutenberg; +${CONTACT})`);
    expect(PLUGIN_VERSION).toBe(MANIFEST.version);
    expect(ua).toMatch(/^[\x20-\x7e]{1,256}$/);
  });

  it('rejects an id that is not in the index and a format that is not offered with not-found', async () => {
    const { host, download } = await start();
    for (const [id, format] of [['999999999', 'epub'], ['345', 'pdf'], ['0345', 'epub'], ['', 'txt']]) {
      const error = await download(id, format).catch((e: unknown) => e);
      expect(error).toBeInstanceOf(PluginFault);
      expect((error as PluginFault).thrown).toMatchObject({ code: 'not-entitled', reason: 'not-found' });
    }
    expect(noRequestOrStorage(host)).toEqual([]);
  });
});
