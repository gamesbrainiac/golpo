// The download route of `getDownload` (DBR-404), run in the SDK's MockHost with a FAKE provider (test/support/fake-provider.ts):
// no network, no real provider, only the placeholder key TEST-KEY.
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeAll, describe, expect, it } from 'vitest';
import { bundlePlugin, type Fixture, type HarnessEngine, loadFixtureDir, MockClock, MockHost, parseFixtureFile, PluginFault } from '@golpoaudio/plugin-sdk';
import { NETWORK_HOSTS } from '../src/hosts.js';
import { base64ToBytes, infoHashOf, sha1Hex } from '../src/debrid/torrent.js';

const DIR = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const MANIFEST = JSON.parse(readFileSync(join(DIR, 'manifest.json'), 'utf8')) as { permissions: { network: string[] } };
const KEY = 'TEST-KEY';
const ID = '56';
const ITEM = 'secret_garden_librivox';
const TORRENT_URL = `https://archive.org/download/${ITEM}/${ITEM}_archive.torrent`;
const INFO = 'd6:lengthi5e4:name1:x12:piece lengthi16e6:pieces20:AAAAAAAAAAAAAAAAAAAAe';
const TORRENT = Buffer.from(`d8:announce3:foo4:info${INFO}e`);
const API = 'https://api.torbox.app/fake';

let bundle: string;
beforeAll(async () => {
  const built = await bundlePlugin({ projectDir: DIR, entry: join(DIR, 'test/support/fake-entry.ts') });
  expect(built.problems).toEqual([]);
  bundle = built.code ?? '';
});

const open: HarnessEngine[] = [];
afterEach(async () => {
  for (const engine of open.splice(0)) await engine.dispose();
});

type Entry = [method: string, path: string, status: number, body?: unknown, headers?: Record<string, string>] | { path: string; failure: 'offline' };

function fake(entries: Entry[]): Fixture[] {
  const fixtures = entries.map((e) =>
    Array.isArray(e)
      ? { request: { method: e[0], url: `${API}/${e[1]}` }, response: { status: e[2], headers: { 'content-type': 'application/json', ...(e[4] ?? {}) }, body: { json: e[3] ?? {} } } }
      : { request: { method: 'GET', url: `${API}/${e.path}` }, failure: { reason: e.failure } },
  );
  return parseFixtureFile(JSON.stringify({ format: 1, fixtures }), 'fake');
}

const torrentFixture = (bytes: Buffer): Fixture[] =>
  parseFixtureFile(
    JSON.stringify({ format: 1, fixtures: [{ request: { method: 'GET', url: TORRENT_URL }, response: { status: 200, body: { base64: bytes.toString('base64') } } }] }),
    'torrent',
  );

interface Options {
  settings?: Record<string, unknown>;
  entries?: Entry[];
  /** The bytes archive.org answers for the torrent; `false` leaves it unanswered. */
  torrent?: Buffer | false;
}

async function load(options: Options = {}) {
  const logs: Array<{ level: string; message?: string; fields?: unknown }> = [];
  const clock = new MockClock();
  const fixtures = [...loadFixtureDir(join(DIR, 'fixtures')), ...(options.torrent === false ? [] : torrentFixture(options.torrent ?? TORRENT)), ...fake(options.entries ?? [])];
  const host = new MockHost({ manifest: MANIFEST, clock, fixtures, onLog: (e) => logs.push(e as never), settings: options.settings ?? {} });
  const engine = await host.load(bundle, { entryPoints: ['search', 'getDetails', 'getDownload'] });
  open.push(engine);
  const fetches = () => host.calls.filter((c) => c.member === 'fetch').map((c) => ({ url: String(c.args[0]), options: (c.args[1] ?? {}) as { headers?: Record<string, string> } }));
  const urls = () => fetches().map((f) => f.url);
  const errors: string[] = [];
  const download = async (id = ID): Promise<any> => {
    try {
      return await engine.call('getDownload', [id]);
    } catch (e) {
      errors.push(String((e as Error).message));
      throw e;
    }
  };
  return { host, engine, logs, clock, urls, fetches, download, errors };
}

const failure = async (promise: Promise<unknown>): Promise<PluginFault> => {
  const error = await promise.then(
    () => undefined,
    (e: unknown) => e,
  );
  expect(error).toBeInstanceOf(PluginFault);
  return error as PluginFault;
};

const torbox = { downloadRoute: 'torbox', torboxApiKey: KEY };
const apiRequests = (urls: string[], path: string) => urls.filter((u) => u.startsWith(`${API}/${path}`));

/** Names and sizes of the 12 files of the direct route, as the archive lists them. */
async function directFiles() {
  const { download } = await load();
  const dl = await download();
  const names = dl.files.map((f: any) => decodeURIComponent(String(f.url).split('/').pop()));
  return { dl, names: names as string[], sizes: dl.files.map((f: any) => f.sizeBytes) as number[] };
}

const readyEntries = async (extra: { sizeOf?: (name: string, size: number) => number | undefined; links?: (name: string, i: number) => string } = {}): Promise<Entry[]> => {
  const { names, sizes } = await directFiles();
  const files = names.flatMap((name, i) => {
    const size = extra.sizeOf === undefined ? sizes[i] : extra.sizeOf(name, sizes[i] as number);
    return size === undefined ? [] : [{ name, size }];
  });
  return [
    ['GET', 'find', 200, { id: null }],
    ['GET', 'cached', 200, { cached: false }],
    ['POST', 'add', 200, { id: 'T1' }],
    ['GET', 'status?id=T1', 200, { state: 'ready' }],
    ['GET', 'files?id=T1', 200, { files }],
    [
      'POST',
      'links?id=T1',
      200,
      { links: names.map((n, i) => (extra.links ?? ((x) => `https://nexus-1.weur.tb-cdn.st/dl/${x}?token=${KEY}`))(n, i)) },
    ],
  ];
};

/** Every place the key could leak: logs, storage writes, every thrown error message. */
function expectNoKey(ctx: Awaited<ReturnType<typeof load>>): void {
  expect(JSON.stringify(ctx.logs)).not.toContain(KEY);
  expect(JSON.stringify(ctx.host.calls.filter((c) => c.member.startsWith('storage.')))).not.toContain(KEY);
  for (const message of ctx.errors) expect(message).not.toContain(KEY);
}

/** The one detail line (DBR-604) of a failure: a warn whose message is not the host's, with no URL, token or key in it. */
function detailLines(ctx: Awaited<ReturnType<typeof load>>): Array<{ message: string; fields: Record<string, unknown> }> {
  const lines = ctx.logs.filter((l) => l.level === 'warn').map((l) => ({ message: String(l.message), fields: (l.fields ?? {}) as Record<string, unknown> }));
  for (const line of lines) expect(JSON.stringify(line)).not.toMatch(/https?:|:\/\/|token=|authorization|bearer|\?/i);
  return lines;
}

describe('route direct (the default)', () => {
  it('reads no key, asks no provider and returns archive.org URLs as before', async () => {
    const ctx = await load({ settings: { torboxApiKey: KEY, premiumizeApiKey: KEY } });
    const dl = await ctx.download();
    expect(dl.files).toHaveLength(12);
    expect(dl.files.every((f: any) => f.url.startsWith(`https://archive.org/download/${ITEM}/`))).toBe(true);
    expect(dl.files.every((f: any) => f.sha256 === undefined && f.headers === undefined)).toBe(true);
    expect(dl.expiresAt).toBeUndefined();
    expect(ctx.host.calls.some((c) => c.member === 'settings.secret')).toBe(false);
    expect(ctx.urls().some((u) => u.includes('/fake/') || u.includes(TORRENT_URL))).toBe(false);
  });

  it('is the same with the route set to direct', async () => {
    const a = await (await load()).download();
    const b = await (await load({ settings: { downloadRoute: 'direct' } })).download();
    expect(b).toEqual(a);
  });
});

describe('a chosen provider without a key', () => {
  it('rejects auth-required with no request at all (torbox)', async () => {
    const ctx = await load({ settings: { downloadRoute: 'torbox' } });
    const fault = await failure(ctx.download());
    expect(fault.thrown?.code).toBe('auth-required');
    expect(fault.message).toContain('No TorBox API key is set');
    expect(ctx.urls()).toEqual([]);
  });

  it("does not count the other provider's key and never reads it", async () => {
    const ctx = await load({ settings: { downloadRoute: 'premiumize', torboxApiKey: KEY } });
    const fault = await failure(ctx.download());
    expect(fault.thrown?.code).toBe('auth-required');
    expect(fault.message).toContain('No Premiumize API key is set');
    expect(ctx.urls()).toEqual([]);
    const reads = ctx.host.calls.filter((c) => c.member === 'settings.secret').map((c) => c.args[0]);
    expect(reads).toEqual(['premiumizeApiKey']);
  });

  it('is never the direct route, whatever the other setting says', async () => {
    const ctx = await load({ settings: { downloadRoute: 'torbox', premiumizeApiKey: KEY } });
    await failure(ctx.download());
    expect(ctx.urls().some((u) => u.endsWith('.mp3'))).toBe(false);
  });
});

describe('handing the torrent to the provider', () => {
  const newItem: Entry[] = [
    ['GET', 'find', 200, { id: null }],
    ['GET', 'cached', 200, { cached: false }],
    ['POST', 'add', 200, { id: 'T1' }],
    ['GET', 'status?id=T1', 200, { state: 'running', percent: 42 }],
  ];

  it('uploads the archive torrent once, stores the id and asks the host to come back with the progress', async () => {
    const ctx = await load({ settings: torbox, entries: newItem });
    const fault = await failure(ctx.download());
    expect(fault.thrown?.code).toBe('rate-limited');
    expect(fault.thrown?.retryAfterSeconds).toBe(30);
    expect(fault.message).toContain('42%');
    expect(apiRequests(ctx.urls(), 'add')).toHaveLength(1);
    expect(await ctx.host.storage.get(`debrid.torbox.${ITEM}`)).toMatchObject({ id: 'T1' });
    expectNoKey(ctx);
  });

  it('only reads the status when asked again, and adds nothing', async () => {
    const ctx = await load({ settings: torbox, entries: newItem });
    await failure(ctx.download());
    const before = ctx.urls().length;
    const fault = await failure(ctx.download());
    expect(fault.thrown?.code).toBe('rate-limited');
    const second = ctx.urls().slice(before).filter((u) => u.includes('/fake/') || u.includes('_archive.torrent'));
    expect(second).toEqual([`${API}/status?id=T1`]);
    expect(apiRequests(ctx.urls(), 'add')).toHaveLength(1);
  });

  it('forgets an id the provider no longer knows and adds again in the same call', async () => {
    const { names, sizes } = await directFiles();
    const files = names.map((name, i) => ({ name, size: sizes[i] }));
    const ctx = await load({
      settings: torbox,
      entries: [
        ['GET', 'find', 200, { id: null }],
        ['GET', 'cached', 200, { cached: false }],
        ['POST', 'add', 200, { id: 'T1' }],
        ['POST', 'add', 200, { id: 'T2' }],
        ['GET', 'status?id=T1', 200, { state: 'running', percent: 1 }],
        ['GET', 'status?id=T1', 200, { state: 'missing' }],
        ['GET', 'status?id=T2', 200, { state: 'ready' }],
        ['GET', 'files?id=T2', 200, { files }],
        ['POST', 'links?id=T2', 200, { links: names.map((n) => `https://nexus-1.weur.tb-cdn.st/dl/${n}`) }],
      ],
    });
    await failure(ctx.download());
    const dl = await ctx.download();
    expect(dl.files).toHaveLength(12);
    expect(apiRequests(ctx.urls(), 'add')).toHaveLength(2);
    expect(await ctx.host.storage.get(`debrid.torbox.${ITEM}`)).toMatchObject({ id: 'T2' });
    expectNoKey(ctx);
  });

  it('counts 8 requests per call and refuses the ninth', async () => {
    const ctx = await load({
      settings: torbox,
      entries: [
        ['GET', 'find', 200, { id: null }],
        ['GET', 'cached', 200, { cached: false }],
        ['POST', 'add', 200, { id: 'T1' }],
        ['GET', 'status?id=T1', 200, { state: 'missing' }],
      ],
    });
    const fault = await failure(ctx.download());
    // torrent, find, cached, add, status (5), then again torrent, find, cached (8), and the second add is refused.
    expect(fault.thrown?.code).toBe('network');
    expect(fault.message).toContain('more than 8');
    const provider = ctx.urls().filter((u) => u.includes('/fake/') || u === TORRENT_URL);
    expect(provider).toHaveLength(8);
    expect(apiRequests(provider, 'add')).toHaveLength(1);
  });

  it('is a network error when the archive torrent is not a torrent', async () => {
    const ctx = await load({ settings: torbox, torrent: Buffer.from('<html>not a torrent</html>'), entries: [] });
    const fault = await failure(ctx.download());
    expect(fault.thrown?.code).toBe('network');
    expect(ctx.urls().filter((u) => u.includes('/fake/'))).toEqual([]);
  });
});

describe('not ready, failed and stalled', () => {
  it('maps a failed transfer to network and removes the stored id', async () => {
    const ctx = await load({
      settings: torbox,
      entries: [
        ['GET', 'find', 200, { id: null }],
        ['GET', 'cached', 200, { cached: false }],
        ['POST', 'add', 200, { id: 'T1' }],
        ['GET', 'status?id=T1', 200, { state: 'failed' }],
      ],
    });
    const fault = await failure(ctx.download());
    expect(fault.thrown?.code).toBe('network');
    expect(fault.message).toContain('TorBox could not fetch this recording');
    expect(await ctx.host.storage.get(`debrid.torbox.${ITEM}`)).toBeNull();
    expect(detailLines(ctx)).toEqual([{ message: 'TorBox could not fetch this recording', fields: { provider: 'torbox', state: 'failed' } }]);
    expectNoKey(ctx);
  });

  it('logs the provider state and percent before a failed transfer (DBR-604)', async () => {
    const ctx = await load({
      settings: torbox,
      entries: [
        ['GET', 'find', 200, { id: null }],
        ['GET', 'cached', 200, { cached: false }],
        ['POST', 'add', 200, { id: 'T1' }],
        ['GET', 'status?id=T1', 200, { state: 'failed', percent: 37.6, providerState: 'stalled (no seeds)' }],
      ],
    });
    await failure(ctx.download());
    expect(detailLines(ctx)).toEqual([
      { message: 'TorBox could not fetch this recording', fields: { provider: 'torbox', state: 'failed', providerState: 'stalled (no seeds)', percent: 38 } },
    ]);
  });

  it('treats 0% ten minutes after the add as stalled', async () => {
    const ctx = await load({
      settings: torbox,
      entries: [
        ['GET', 'find', 200, { id: null }],
        ['GET', 'cached', 200, { cached: false }],
        ['POST', 'add', 200, { id: 'T1' }],
        ['GET', 'status?id=T1', 200, { state: 'running', percent: 0 }],
      ],
    });
    expect((await failure(ctx.download())).thrown?.code).toBe('rate-limited');
    ctx.clock.advance(11 * 60 * 1000);
    const fault = await failure(ctx.download());
    expect(fault.thrown?.code).toBe('network');
    expect(await ctx.host.storage.get(`debrid.torbox.${ITEM}`)).toBeNull();
    // One line for the stall, none for the first, still-preparing call.
    expect(detailLines(ctx)).toEqual([
      { message: 'TorBox did not start this recording in time', fields: { provider: 'torbox', state: 'stalled', percent: 0, waitedMinutes: 11 } },
    ]);
  });
});

describe('a ready provider copy', () => {
  it('returns the same files, order and archive sizes as the direct route, with links that expire in 50 minutes', async () => {
    const direct = await directFiles();
    const ctx = await load({ settings: torbox, entries: await readyEntries() });
    const dl = await ctx.download();
    expect(dl.files.map((f: any) => f.sizeBytes)).toEqual(direct.sizes);
    expect(dl.files.map((f: any) => f.mimeType)).toEqual(direct.dl.files.map((f: any) => f.mimeType));
    expect(dl.chapters).toEqual(direct.dl.chapters);
    expect(dl.files.every((f: any) => f.url.includes('.tb-cdn.st/') && f.headers === undefined && f.sha256 === undefined)).toBe(true);
    expect(Date.parse(dl.expiresAt) - ctx.clock.now()).toBe(50 * 60 * 1000);
    expect(ctx.urls().filter((u) => u.endsWith('.mp3'))).toEqual([]);
    expect(ctx.urls().filter((u) => u.includes('/fake/') || u === TORRENT_URL).length).toBeLessThanOrEqual(8);
    expectNoKey(ctx);
  });

  it('sends the key only to the provider API, never to archive.org', async () => {
    const ctx = await load({ settings: torbox, entries: await readyEntries() });
    await ctx.download();
    for (const f of ctx.fetches()) {
      const carries = JSON.stringify(f.options.headers ?? {}).includes(KEY) || f.url.includes(KEY);
      expect(carries).toBe(f.url.startsWith('https://api.torbox.app/'));
    }
    const archive = ctx.fetches().filter((f) => f.url.startsWith('https://archive.org/') || f.url.startsWith('https://librivox.org/'));
    expect(archive.length).toBeGreaterThanOrEqual(3);
    for (const f of archive) expect(Object.keys(f.options.headers ?? {})).toEqual([]);
  });

  it('asks the provider for fresh links on a refresh and returns the same files', async () => {
    const { names } = await directFiles();
    const entries = await readyEntries();
    const links = entries.find((e) => Array.isArray(e) && e[1] === 'links?id=T1') as [string, string, number, { links: string[] }];
    const second = names.map((n) => `https://nexus-2.weur.tb-cdn.st/dl2/${n}`);
    const ctx = await load({ settings: torbox, entries: [...entries.slice(0, 5), links, ['POST', 'links?id=T1', 200, { links: second }]] });
    const first = await ctx.download();
    ctx.clock.advance(51 * 60 * 1000);
    const again = await ctx.download();
    expect(again.files.map((f: any) => f.sizeBytes)).toEqual(first.files.map((f: any) => f.sizeBytes));
    expect(again.files.map((f: any) => f.url)).not.toEqual(first.files.map((f: any) => f.url));
    expect(apiRequests(ctx.urls(), 'add')).toHaveLength(1);
  });

  it('is a network error when the provider lists a file with another size', async () => {
    const ctx = await load({ settings: torbox, entries: await readyEntries({ sizeOf: (name, size) => (name.includes('_03_') ? size + 1 : size) }) });
    const fault = await failure(ctx.download());
    expect(fault.thrown?.code).toBe('network');
    expect(fault.message).toContain("TorBox's copy does not match archive.org");
    const [line, ...more] = detailLines(ctx);
    expect(more).toEqual([]);
    expect(line?.message).toBe("TorBox's copy differs in size from archive.org");
    expect(line?.fields).toMatchObject({ provider: 'torbox', actualBytes: (line?.fields['expectedBytes'] as number) + 1 });
    expect(String(line?.fields['file'])).toContain('secretgarden_03_');
  });

  it('is not-entitled, naming the file, when the provider lacks a chosen file', async () => {
    const ctx = await load({ settings: torbox, entries: await readyEntries({ sizeOf: (name, size) => (name.includes('_05_') ? undefined : size) }) });
    const fault = await failure(ctx.download());
    expect(fault.thrown?.code).toBe('not-entitled');
    expect(fault.message).toContain('secretgarden_05_burnett_64kb.mp3');
    const [line, ...more] = detailLines(ctx);
    expect(more).toEqual([]);
    expect(line).toEqual({
      message: "TorBox's copy lacks a chosen file",
      fields: { provider: 'torbox', offered: 11, singleArchive: false, extensions: ['mp3'], chosen: 12, missing: 'secretgarden_05_burnett_64kb.mp3' },
    });
  });

  it('is not-entitled with a plain reason in the error and the log when the ready copy is one archive file (DBR-603)', async () => {
    const entries = (await readyEntries()).map((e) => (Array.isArray(e) && e[1] === 'files?id=T1' ? (['GET', 'files?id=T1', 200, { files: [{ name: 'secretgarden.zip', size: 99 }] }] as Entry) : e));
    const ctx = await load({ settings: torbox, entries });
    const fault = await failure(ctx.download());
    const reason =
      'TorBox offers this recording only as one archive file (secretgarden.zip), so its chapters cannot be downloaded separately; use the LibriVox (archive.org) route for this book';
    expect(fault.thrown).toMatchObject({ code: 'not-entitled', message: reason });
    expect(ctx.logs).toEqual([expect.objectContaining({ level: 'warn', message: reason })]);
    expect(detailLines(ctx)[0]?.fields).toEqual({ provider: 'torbox', files: 1, offered: 1, singleArchive: true, extensions: ['zip'], chosen: 12 });
    expect(apiRequests(ctx.urls(), 'links')).toEqual([]);
    expectNoKey(ctx);
  });

  it.each(['nexus-7.xyz.tb-cdn.st', 'node-3.cdn-of-the-day.net'])('returns a link on a server that nobody listed: %s', async (server) => {
    const link = (n: string) => `https://${server}/dl/${n}?token=${KEY}`;
    const ctx = await load({ settings: torbox, entries: await readyEntries({ links: (n, i) => (i === 3 ? link(n) : `https://nexus-1.weur.tb-cdn.st/dl/${n}?token=${KEY}`) }) });
    const dl = await ctx.download();
    expect(dl.files).toHaveLength(12);
    expect(new URL(dl.files[3].url).host).toBe(server);
    // The plugin hands the link on and never asks that server for anything itself.
    expect(ctx.urls().filter((u) => new URL(u).host === server)).toEqual([]);
    expect(ctx.logs.filter((l) => l.level === 'warn')).toEqual([]);
    expectNoKey(ctx);
  });

  it.each([
    ['a link that is not https', (n: string) => `http://nexus-1.weur.tb-cdn.st/dl/${n}?token=${KEY}`],
    ['another port', (n: string) => `https://nexus-1.weur.tb-cdn.st:8443/dl/${n}?token=${KEY}`],
    ['a user part', (n: string) => `https://${KEY}@node.example/dl/${n}`],
    ['an IP address', (n: string) => `https://192.168.1.1/dl/${n}?token=${KEY}`],
    ['a local name', (n: string) => `https://nas.local/dl/${n}?token=${KEY}`],
  ])('refuses %s with the plain message and one line without the address', async (_name, link) => {
    const ctx = await load({ settings: torbox, entries: await readyEntries({ links: link }) });
    const fault = await failure(ctx.download());
    expect(fault.thrown).toMatchObject({ code: 'network', message: 'TorBox returned a link that is not usable' });
    expect(detailLines(ctx)).toEqual([{ message: 'a download link has an address the plugin does not use', fields: { provider: 'torbox' } }]);
    expect(JSON.stringify(ctx.logs)).not.toMatch(/token|\/dl\/|https?:|nas\.local|192\.168/);
    expectNoKey(ctx);
  });

  it('refuses an API permalink', async () => {
    const ctx = await load({ settings: torbox, entries: await readyEntries({ links: (n) => `https://api.torbox.app/v1/api/torrents/requestdl?token=${KEY}&file=${n}` }) });
    expect((await failure(ctx.download())).thrown?.code).toBe('network');
    expectNoKey(ctx);
  });

  it('writes nothing to storage that holds the key or a link', async () => {
    const ctx = await load({ settings: torbox, entries: await readyEntries() });
    await ctx.download();
    const writes = JSON.stringify(ctx.host.calls.filter((c) => c.member === 'storage.set' && String(c.args[0]).startsWith('debrid.')));
    expect(writes).not.toContain(KEY);
    expect(writes).not.toContain('tb-cdn');
  });
});

describe('provider failures', () => {
  it('maps a 500 to network and never asks archive.org for a file', async () => {
    const ctx = await load({ settings: torbox, entries: [['GET', 'find', 500, {}]] });
    const fault = await failure(ctx.download());
    expect(fault.thrown?.code).toBe('network');
    expect(ctx.urls().filter((u) => u.endsWith('.mp3'))).toEqual([]);
    expectNoKey(ctx);
  });

  it("passes the provider's own error codes through", async () => {
    expect((await failure((await load({ settings: torbox, entries: [['GET', 'find', 401, {}]] })).download())).thrown?.code).toBe('auth-required');
    const limited = await failure((await load({ settings: torbox, entries: [['GET', 'find', 429, {}, { 'retry-after': '45' }]] })).download());
    expect(limited.thrown?.code).toBe('rate-limited');
    expect(limited.thrown?.retryAfterSeconds).toBe(45);
  });

  it("rethrows the host's offline error unchanged", async () => {
    const ctx = await load({ settings: torbox, entries: [{ path: 'find', failure: 'offline' }] });
    const fault = await failure(ctx.download());
    expect(fault.thrown?.code).toBe('network');
    expect(fault.thrown?.reason).toBe('offline');
  });

  it('replaces an error message of the provider that holds the key', async () => {
    const ctx = await load({ settings: torbox, entries: [['GET', 'find', 418, {}]] });
    const fault = await failure(ctx.download());
    expect(fault.thrown?.code).toBe('network');
    expect(fault.message).not.toContain(KEY);
    expect(detailLines(ctx)).toEqual([{ message: 'a provider failure message carried the key and was replaced', fields: { provider: 'torbox', status: 418 } }]);
    expectNoKey(ctx);
  });
});

describe('support code', () => {
  it('keeps the plugin host list equal to manifest.json and to index.ts', () => {
    expect([...NETWORK_HOSTS]).toEqual(MANIFEST.permissions.network);
    const index = readFileSync(join(DIR, 'src/index.ts'), 'utf8');
    for (const host of NETWORK_HOSTS) expect(index).toContain(`'${host}'`);
  });

  it('computes SHA-1 and the info hash like Node', () => {
    for (const text of ['', 'abc', 'x'.repeat(55), 'x'.repeat(56), 'x'.repeat(64), 'x'.repeat(1000)]) {
      expect(sha1Hex(Buffer.from(text))).toBe(createHash('sha1').update(text).digest('hex'));
    }
    expect(infoHashOf(new Uint8Array(TORRENT))).toBe(createHash('sha1').update(INFO).digest('hex'));
    expect(infoHashOf(new Uint8Array(Buffer.from('not a torrent')))).toBeUndefined();
    expect(infoHashOf(new Uint8Array(Buffer.from('d3:fooi1ee')))).toBeUndefined();
    expect(Buffer.from(base64ToBytes(TORRENT.toString('base64')) as Uint8Array).equals(TORRENT)).toBe(true);
  });
});
