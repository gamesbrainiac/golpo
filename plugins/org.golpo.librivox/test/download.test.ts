// `getDownload` of the LibriVox plugin (REF-207), run in the SDK's MockHost with the fixtures: no network.
import { readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeAll, describe, expect, it } from 'vitest';
import { bundlePlugin, type Fixture, type HarnessEngine, MockHost, parseFixtureFile, PluginFault } from '@golpo/plugin-sdk';

const DIR = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const MANIFEST = JSON.parse(readFileSync(join(DIR, 'manifest.json'), 'utf8')) as { permissions: { network: string[] } };
const FEED = 'https://librivox.org/api/feed/audiobooks?format=json&extended=1';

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

function inline(entries: Array<[string, number, unknown]>): Fixture[] {
  const fixtures = entries.map(([url, status, body]) => ({
    request: { method: 'GET', url },
    response: { status, headers: { 'content-type': 'application/json' }, body: { json: body } },
  }));
  return parseFixtureFile(JSON.stringify({ format: 1, fixtures }), 'inline');
}

async function load(fixtures?: Fixture[]) {
  const logs: Array<{ level: string }> = [];
  const host = new MockHost({ manifest: MANIFEST, onLog: (e) => logs.push(e), ...(fixtures === undefined ? { fixturesDir: join(DIR, 'fixtures') } : { fixtures }) });
  const engine = await host.load(bundle, { entryPoints: ['search', 'getDetails', 'getDownload'] });
  open.push(engine);
  host.clock.advance(1000);
  const urls = () => host.calls.filter((c) => c.member === 'fetch').map((c) => String(c.args[0]));
  return { host, logs, urls, download: async (id: string): Promise<any> => engine.call('getDownload', [id]) };
}

const failure = async (promise: Promise<unknown>): Promise<PluginFault> => {
  const error = await promise.then(
    () => undefined,
    (e: unknown) => e,
  );
  expect(error).toBeInstanceOf(PluginFault);
  return error as PluginFault;
};

const book = (sections: unknown[]) => ({
  books: [{ id: '77', title: 'T', url_librivox: 'https://librivox.org/t/', url_iarchive: 'https://archive.org/details/t_librivox', sections }],
});
const section = (n: number, listen?: string) => ({ section_number: String(n), title: `Part ${n}`, playtime: '60', ...(listen ? { listen_url: listen } : {}) });
const meta = (files: unknown[]) => ({ metadata: { identifier: 't_librivox' }, files });
const mp3 = (n: number, size?: string) => ({ name: `t_${String(n).padStart(2, '0')}_x_64kb.mp3`, format: '64Kbps MP3', ...(size ? { size } : {}) });

describe('getDownload with the recorded fixtures', () => {
  it('returns 12 ordered files with sizes, 12 chapters and no content key', async () => {
    const { download, urls } = await load();
    const dl = await download('56');
    expect(dl.files).toHaveLength(12);
    expect(dl.chapters).toHaveLength(12);
    expect(dl.contentKey).toBeUndefined();
    dl.files.forEach((f: any, i: number) => {
      expect(f.url).toBe(`https://archive.org/download/secret_garden_librivox/secretgarden_${String(i + 1).padStart(2, '0')}_burnett_64kb.mp3`);
      expect(f.mimeType).toBe('audio/mpeg');
      expect(Number.isInteger(f.sizeBytes) && f.sizeBytes > 0).toBe(true);
      expect(f.sha256).toBeUndefined();
    });
    expect(dl.files[0].sizeBytes).toBe(6469090);
    expect(new Set(dl.files.map((f: any) => f.url)).size).toBe(12);
    expect(urls()).toEqual([`${FEED}&id=56`, 'https://archive.org/metadata/secret_garden_librivox']);
  });

  it('rejects with not-entitled, naming the file, when one file has no known size', async () => {
    const { download } = await load();
    const fault = await failure(download('10001'));
    expect(fault.thrown?.code).toBe('not-entitled');
    expect(fault.thrown?.reason).toBeUndefined();
    expect(fault.message).toMatch(/no known size/);
  });

  it.each([['0'], ['abc'], [undefined]])('rejects a file whose listed size is %s', async (size) => {
    const { download } = await load(
      inline([
        [`${FEED}&id=77`, 200, book([section(1)])],
        ['https://archive.org/metadata/t_librivox', 200, meta([size === undefined ? { name: 't_01_x_64kb.mp3', format: '64Kbps MP3' } : mp3(1, size)])],
      ]),
    );
    const fault = await failure(download('77'));
    expect(fault.thrown?.code).toBe('not-entitled');
    expect(fault.thrown?.reason).toBeUndefined();
    expect(fault.message).toMatch(/no known size/);
  });

  it('rejects with not-entitled, naming the incomplete recording, when a section has no file', async () => {
    const { download } = await load();
    const fault = await failure(download('10002'));
    expect(fault.thrown?.code).toBe('not-entitled');
    expect(fault.thrown?.reason).toBeUndefined();
    expect(fault.message).toMatch(/incomplete recording/);
  });

  it('rejects an unknown recording as not-found and sends one request', async () => {
    const { download, urls } = await load();
    const fault = await failure(download('999999999'));
    expect(fault.thrown?.code).toBe('not-entitled');
    expect(fault.thrown?.reason).toBe('not-found');
    expect(urls()).toHaveLength(1);
  });

  it('treats an id that is not a catalogue id as unknown without a request', async () => {
    const { download, urls } = await load();
    expect((await failure(download('../x'))).thrown?.reason).toBe('not-found');
    expect(urls()).toHaveLength(0);
  });
});

describe('getDownload pairing', () => {
  it('pairs by the name in listen_url, in section order, whatever the file order', async () => {
    const { download } = await load(
      inline([
        [`${FEED}&id=77`, 200, book([section(2, 'https://www.archive.org/download/t_librivox/b.mp3'), section(1, 'https://www.archive.org/download/t_librivox/a.mp3')])],
        ['https://archive.org/metadata/t_librivox', 200, meta([{ name: 'b.mp3', format: 'VBR MP3', size: '20' }, { name: 'a.mp3', format: 'VBR MP3', size: '10' }])],
      ]),
    );
    const dl = await download('77');
    expect(dl.files.map((f: any) => f.sizeBytes)).toEqual([10, 20]);
    expect(dl.chapters.map((c: any) => c.title)).toEqual(['Part 1', 'Part 2']);
  });

  it('pairs by the section number in the 64 kbps names and ignores other formats', async () => {
    const { download } = await load(
      inline([
        [`${FEED}&id=77`, 200, book([section(1), section(2)])],
        ['https://archive.org/metadata/t_librivox', 200, meta([mp3(2, '200'), { name: 't_01_x_128kb.mp3', format: '128Kbps MP3', size: '999' }, mp3(1, '100'), { name: 't_01.ogg', format: 'Ogg Vorbis', size: '5' }])],
      ]),
    );
    expect((await download('77')).files.map((f: any) => f.sizeBytes)).toEqual([100, 200]);
  });

  it('rejects when two sections would share a file', async () => {
    const { download } = await load(
      inline([
        [`${FEED}&id=77`, 200, book([section(1, 'https://x/t_01_x_64kb.mp3'), section(2, 'https://x/t_01_x_64kb.mp3')])],
        ['https://archive.org/metadata/t_librivox', 200, meta([mp3(1, '1')])],
      ]),
    );
    expect((await failure(download('77'))).thrown?.code).toBe('not-entitled');
  });

  it('is a network error when the archive answers something that is not item metadata', async () => {
    const { download } = await load(
      inline([
        [`${FEED}&id=77`, 200, book([section(1)])],
        ['https://archive.org/metadata/t_librivox', 200, { nope: true }],
      ]),
    );
    const fault = await failure(download('77'));
    expect(fault.thrown?.code).toBe('network');
  });

  it('maps an archive 503 to rate-limited through the shared client', async () => {
    const { download } = await load(
      inline([
        [`${FEED}&id=77`, 200, book([section(1)])],
        ['https://archive.org/metadata/t_librivox', 503, {}],
      ]),
    );
    expect((await failure(download('77'))).thrown?.code).toBe('rate-limited');
  });
});
