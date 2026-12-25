// The TorBox provider (DBR-405) on the scrubbed fixtures in fixtures/debrid: no network, only the placeholder key.
// Two layers: the provider's methods one by one (test/support/torbox-entry.ts), and the whole route with the real
// plugin entry, where the TorBox fixtures are generated for the 12-section test recording.
import { readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeAll, describe, expect, it } from 'vitest';
import { bundlePlugin, type Fixture, type HarnessEngine, loadFixtureDir, MockClock, MockHost, parseFixtureFile, type PluginFault } from '@golpoaudio/plugin-sdk';
import { base64ToBytes, infoHashOf } from '../src/debrid/torrent.js';

const DIR = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const MANIFEST = JSON.parse(readFileSync(join(DIR, 'manifest.json'), 'utf8')) as { permissions: { network: string[] } };
const KEY = 'TEST-KEY';
const HASH = '1111111111222222222233333333334444444444';
const API = 'https://api.torbox.app/v1/api/torrents';
const ITEM = 'secret_garden_librivox';
const TORRENT_URL = `https://archive.org/download/${ITEM}/${ITEM}_archive.torrent`;
const TORRENT = Buffer.from('d8:announce3:foo4:infod6:lengthi5e4:name1:x12:piece lengthi16e6:pieces20:AAAAAAAAAAAAAAAAAAAAee');

const debridFixtures = (...names: string[]): Fixture[] =>
  names.flatMap((n) => parseFixtureFile(readFileSync(join(DIR, 'fixtures/debrid', `${n}.json`), 'utf8'), n));

const json = (status: number, body: unknown, headers: Record<string, string> = {}) => ({ status, headers: { 'content-type': 'application/json', ...headers }, body: { json: body } });
const inline = (entries: Array<{ method?: string; url: string; response?: unknown; failure?: { reason: string } }>): Fixture[] =>
  parseFixtureFile(JSON.stringify({ format: 1, fixtures: entries.map((e) => ({ request: { method: e.method ?? 'GET', url: e.url }, ...(e.failure ? { failure: e.failure } : { response: e.response }) })) }), 'inline');

const open: HarnessEngine[] = [];
afterEach(async () => {
  for (const engine of open.splice(0)) await engine.dispose();
});

let providerBundle = '';
let pluginBundle = '';
beforeAll(async () => {
  const a = await bundlePlugin({ projectDir: DIR, entry: join(DIR, 'test/support/torbox-entry.ts') });
  expect(a.problems).toEqual([]);
  providerBundle = a.code ?? '';
  const b = await bundlePlugin({ projectDir: DIR, entry: join(DIR, 'src/index.ts') });
  expect(b.problems).toEqual([]);
  pluginBundle = b.code ?? '';
});

type Answer = { ok: true; value: any } | { ok: false; code: string; message: string; retryAfterSeconds?: number; reason?: string };

/** Runs provider methods in one engine (so `status` then `files` share the provider object's memory of one flow). */
async function provider(fixtures: Fixture[]) {
  const logs: unknown[] = [];
  const host = new MockHost({ manifest: MANIFEST, clock: new MockClock(), fixtures, onLog: (e) => logs.push(e) });
  const engine = await host.load(providerBundle, { entryPoints: ['search', 'getDetails', 'getDownload'] });
  open.push(engine);
  const messages: string[] = [];
  const run = async (op: string, ...args: unknown[]): Promise<Answer> => {
    const answer = (await engine.call('getDownload', [JSON.stringify({ op, key: KEY, args })])) as Answer;
    if (!answer.ok) messages.push(answer.message);
    return answer;
  };
  const fetches = () => host.calls.filter((c) => c.member === 'fetch').map((c) => ({ url: String(c.args[0]), options: (c.args[1] ?? {}) as { method?: string; headers?: Record<string, string>; body?: unknown } }));
  const clean = () => {
    expect(JSON.stringify(logs)).not.toContain(KEY);
    expect(host.calls.filter((c) => c.member.startsWith('storage.'))).toEqual([]);
    for (const m of messages) expect(m).not.toContain(KEY);
  };
  return { host, engine, run, fetches, clean, logs };
}

const ok = (a: Answer): any => {
  expect(a).toMatchObject({ ok: true });
  return (a as { value: unknown }).value;
};
const bad = (a: Answer): Extract<Answer, { ok: false }> => {
  expect(a.ok).toBe(false);
  return a as Extract<Answer, { ok: false }>;
};

/** A request carries the key when its Authorization header or its URL does. */
const carriesKey = (f: { url: string; options: { headers?: Record<string, string> } }): boolean =>
  f.url.includes(KEY) || Object.entries(f.options.headers ?? {}).some(([n, v]) => n.toLowerCase() === 'authorization' || v.includes(KEY));

describe('find, isCached, add', () => {
  it('finds a transfer by info hash in the account list, or says there is none', async () => {
    const hit = await provider(debridFixtures('torbox-find-hit'));
    expect(ok(await hit.run('find', HASH))).toBe('4201');
    const miss = await provider(debridFixtures('torbox-find-miss'));
    expect(ok(await miss.run('find', HASH))).toBeUndefined();
    hit.clean();
  });

  it('reads the cache answer: a list entry for the hash is a hit, an empty list a miss', async () => {
    expect(ok(await (await provider(debridFixtures('torbox-cache-hit'))).run('isCached', HASH))).toBe(true);
    expect(ok(await (await provider(debridFixtures('torbox-cache-miss'))).run('isCached', HASH))).toBe(false);
  });

  it('adds the torrent as a multipart upload with seed=3 and allow_zip=false, Bearer header only', async () => {
    const p = await provider(debridFixtures('torbox-add'));
    const base64 = TORRENT.toString('base64');
    expect(ok(await p.run('add', { infoHash: HASH, base64 }, false))).toBe('4201');
    const [request] = p.fetches();
    expect(request?.url).toBe(`${API}/createtorrent`);
    expect(request?.options.method).toBe('POST');
    expect(request?.options.headers?.['authorization']).toBe(`Bearer ${KEY}`);
    const type = request?.options.headers?.['content-type'] ?? '';
    const boundary = /^multipart\/form-data; boundary=(.+)$/.exec(type)?.[1];
    expect(boundary).toBeDefined();
    const body = Buffer.from(((request?.options.body ?? {}) as { base64: string }).base64, 'base64');
    const text = body.toString('latin1');
    expect(text.startsWith(`--${boundary}\r\n`)).toBe(true);
    expect(text.endsWith(`--${boundary}--\r\n`)).toBe(true);
    expect(text).toContain('Content-Disposition: form-data; name="file"; filename="archive.torrent"');
    expect(text).toContain('Content-Disposition: form-data; name="seed"\r\n\r\n3\r\n');
    expect(text).toContain('Content-Disposition: form-data; name="allow_zip"\r\n\r\nfalse\r\n');
    expect(body.includes(TORRENT)).toBe(true);
    expect(request?.url).not.toContain(KEY);
    p.clean();
  });

  it('the multipart payload round-trips arbitrary torrent bytes', async () => {
    const bytes = Buffer.from(Array.from({ length: 300 }, (_, i) => (i * 7) % 256));
    const p = await provider(debridFixtures('torbox-add'));
    await p.run('add', { infoHash: HASH, base64: bytes.toString('base64') }, true);
    const sent = Buffer.from(((p.fetches()[0]?.options.body ?? {}) as { base64: string }).base64, 'base64');
    expect(sent.includes(bytes)).toBe(true);
    expect(base64ToBytes(bytes.toString('base64'))?.length).toBe(300);
  });
});

describe('status, files, links', () => {
  const statuses = debridFixtures('torbox-status-running', 'torbox-status-copying', 'torbox-status-ready', 'torbox-status-failed', 'torbox-status-missing', 'torbox-status-server-error');

  it('maps the transfer states: ready means download_present, finished-but-copying is running', async () => {
    const p = await provider(statuses);
    expect(ok(await p.run('status', '4201'))).toEqual({ state: 'running', percent: 40, providerState: 'downloading', stage: 'fetching', progress: 0.4 });
    expect(ok(await p.run('status', '4202'))).toMatchObject({ state: 'running' });
    expect(ok(await p.run('status', '4203'))).toEqual({ state: 'ready' });
    expect(ok(await p.run('status', '4300'))).toMatchObject({ state: 'failed' });
    expect(ok(await p.run('status', '4404'))).toEqual({ state: 'missing' });
    expect(ok(await p.run('status', 'not-a-number'))).toEqual({ state: 'missing' });
    p.clean();
  });

  it('lists the files from the status answer with no second request, names without the torrent folder', async () => {
    const p = await provider(statuses);
    await p.run('status', '4203');
    const files = ok(await p.run('files', '4203'));
    expect(files).toEqual([
      { name: 'beacon_test_librivox_01_64kb.mp3', size: 1048576 },
      { name: 'beacon_test_librivox_02_64kb.mp3', size: 2097152 },
      { name: 'beacon_test_librivox_03_64kb.mp3', size: 3145728 },
    ]);
    expect(p.fetches()).toHaveLength(1);
  });

  it('asks again for the files when status was not called first', async () => {
    const p = await provider(statuses);
    expect(ok(await p.run('files', '4203'))).toHaveLength(3);
    expect(p.fetches()).toHaveLength(1);
  });

  it('requests the links in one batch call: integer file_ids, token in the query, redirect=false, no permalink', async () => {
    const p = await provider([...statuses, ...debridFixtures('torbox-links')]);
    await p.run('status', '4203');
    const files = ok(await p.run('files', '4203'));
    const links = ok(await p.run('links', '4203', files)) as string[];
    expect(links).toHaveLength(3);
    for (const link of links) {
      expect(new URL(link).host.endsWith('.weur.tb-cdn.st')).toBe(true);
      expect(new URL(link).host).not.toBe('api.torbox.app');
    }
    const batch = p.fetches().filter((f) => f.url.includes('requestdl'));
    expect(batch).toHaveLength(1);
    expect(batch[0]?.url).toBe(`${API}/requestdl/batch?token=${KEY}&torrent_id=4203&redirect=false`);
    expect(batch[0]?.options.method).toBe('POST');
    expect(batch[0]?.options.headers?.['authorization']).toBeUndefined();
    const sent = JSON.parse(String(batch[0]?.options.body)) as { file_ids: unknown[] };
    expect(sent.file_ids).toEqual([1, 2, 3]);
    expect(sent.file_ids.every((n) => Number.isInteger(n))).toBe(true);
    expect(p.fetches()).toHaveLength(2); // one myitem and one batch for the whole ready flow
  });

  it('every request that carries the key goes to api.torbox.app', async () => {
    const p = await provider([...statuses, ...debridFixtures('torbox-links', 'torbox-find-hit', 'torbox-cache-hit', 'torbox-add')]);
    await p.run('find', HASH);
    await p.run('isCached', HASH);
    await p.run('add', { infoHash: HASH, base64: TORRENT.toString('base64') }, true);
    await p.run('status', '4203');
    await p.run('links', '4203', ok(await p.run('files', '4203')));
    const all = p.fetches();
    expect(all.length).toBeGreaterThanOrEqual(5);
    for (const f of all) {
      expect(new URL(f.url).host).toBe('api.torbox.app');
      if (carriesKey(f)) expect(new URL(f.url).host).toBe('api.torbox.app');
    }
    expect(all.some(carriesKey)).toBe(true);
    p.clean();
  });
});

describe('archive or separate files (DBR-603)', () => {
  it('keeps the files a cached copy lists, without another request: one zip, or the separate files', async () => {
    const zip = await provider(debridFixtures('torbox-cache-hit-zip'));
    expect(ok(await zip.run('isCached', HASH))).toBe(true);
    expect(ok(await zip.run('cachedFiles', HASH))).toEqual([{ name: 'beacon_test_librivox.zip', size: 6291456 }]);
    const separate = await provider(debridFixtures('torbox-cache-hit'));
    expect(ok(await separate.run('isCached', HASH))).toBe(true);
    expect(ok(await separate.run('cachedFiles', HASH))).toHaveLength(3);
    const miss = await provider(debridFixtures('torbox-cache-miss'));
    expect(ok(await miss.run('isCached', HASH))).toBe(false);
    expect(ok(await miss.run('cachedFiles', HASH))).toBeUndefined();
    expect(zip.fetches()).toHaveLength(1);
    zip.clean();
  });

  it('reads a ready item that is one zip as one file, and a ready item of separate files as each file', async () => {
    const p = await provider(debridFixtures('torbox-status-ready-zip', 'torbox-status-ready-separate'));
    expect(ok(await p.run('status', '4205'))).toEqual({ state: 'ready' });
    expect(ok(await p.run('files', '4205'))).toEqual([{ name: 'beacon_test_librivox.zip', size: 6291456 }]);
    expect(ok(await p.run('status', '4206'))).toEqual({ state: 'ready' });
    const files = ok(await p.run('files', '4206')) as Array<{ name: string }>;
    expect(files).toHaveLength(7);
    expect(files.map((f) => f.name)).toContain('beacon_test_librivox_02_64kb.mp3');
    p.clean();
  });
});

describe('error mapping', () => {
  const mylist = `${API}/mylist?bypass_cache=true`;
  const answering = (status: number, body: unknown, headers: Record<string, string> = {}) => provider(inline([{ url: mylist, response: json(status, body, headers) }]));
  const fail = (error: string) => ({ success: false, error, detail: 'Account text that must not be repeated: user@example.invalid', data: null });

  it('401 BAD_TOKEN and NO_AUTH, and 403 BAD_TOKEN, are auth-required', async () => {
    for (const [status, code] of [[401, 'BAD_TOKEN'], [401, 'NO_AUTH'], [403, 'BAD_TOKEN']] as const) {
      const p = await answering(status, fail(code));
      const e = bad(await p.run('find', HASH));
      expect(e.code).toBe('auth-required');
      expect(e.message).toBe('TorBox did not accept the API key');
      p.clean();
    }
  });

  it('the plan, slot and quota codes are not-entitled, whatever the status, and the answer text is not repeated', async () => {
    const add = await provider(debridFixtures('torbox-add-quota'));
    const quota = bad(await add.run('add', { infoHash: HASH, base64: TORRENT.toString('base64') }, false));
    expect(quota.code).toBe('not-entitled');
    expect(quota.message).toContain('download slots');
    for (const [status, code] of [[403, 'PLAN_RESTRICTED_FEATURE'], [429, 'MONTHLY_LIMIT'], [429, 'DAILY_BANDWIDTH_LIMIT_EXCEEDED'], [400, 'DOWNLOAD_TOO_LARGE']] as const) {
      const p = await answering(status, fail(code));
      const e = bad(await p.run('find', HASH));
      expect(e.code).toBe('not-entitled');
      expect(e.message).not.toContain('user@example');
    }
  });

  it('429 is rate-limited with Retry-After seconds, or 30 when absent', async () => {
    const withHeader = bad(await (await provider(debridFixtures('torbox-add-rate-limited'))).run('add', { infoHash: HASH, base64: TORRENT.toString('base64') }, false));
    expect(withHeader).toMatchObject({ code: 'rate-limited', retryAfterSeconds: 45 });
    const without = bad(await (await answering(429, fail('RATE_LIMIT_EXCEEDED'))).run('find', HASH));
    expect(without).toMatchObject({ code: 'rate-limited', retryAfterSeconds: 30 });
  });

  it('5xx and a wrong-shaped answer are network', async () => {
    const server = bad(await (await provider(debridFixtures('torbox-status-server-error'))).run('status', '4500'));
    expect(server.code).toBe('network');
    for (const body of [{ success: true, data: { not: 'a list' } }, { success: true, data: [{ hash: 5 }, 'x'] }, 'plain text']) {
      const answer = await (await answering(200, body)).run('find', HASH);
      if (answer.ok) expect(answer.value).toBeUndefined();
      else expect(answer.code).toBe('network');
    }
    expect(bad(await (await answering(200, { success: true, data: { not: 'a list' } })).run('find', HASH)).code).toBe('network');
    expect(bad(await (await answering(404, fail('ENDPOINT_NOT_FOUND'))).run('find', HASH)).code).toBe('network');
  });

  it('a transport error propagates unchanged', async () => {
    const p = await provider(inline([{ url: mylist, failure: { reason: 'offline' } }]));
    // The host's own error comes back from `ctx.fetch` and leaves the provider unchanged: code and reason intact.
    expect(bad(await p.run('find', HASH))).toMatchObject({ code: 'network', reason: 'offline' });
  });

  it('a batch answer that lacks a file is network, never a partial list', async () => {
    const url = `${API}/requestdl/batch?token=${KEY}&torrent_id=4203&redirect=false`;
    const partial = inline([
      {
        method: 'POST',
        url,
        response: json(200, { success: true, data: [{ file_id: 1, success: true, url: 'https://nexus-1.weur.tb-cdn.st/dl/a?token=TEST-KEY' }, { file_id: 2, success: false, url: null, error: 'DATABASE_ERROR' }] }),
      },
    ]);
    const p = await provider([...debridFixtures('torbox-status-ready'), ...partial]);
    await p.run('status', '4203');
    const files = ok(await p.run('files', '4203')).slice(0, 2);
    expect(bad(await p.run('links', '4203', files)).code).toBe('network');
    p.clean();
  });
});

describe('the whole route with the real entry', () => {
  /** The 12 files of the direct route (name and size), read from a direct download in the same fixtures. */
  async function archiveFiles() {
    const host = new MockHost({ manifest: MANIFEST, clock: new MockClock(), fixtures: loadFixtureDir(join(DIR, 'fixtures')), settings: {} });
    const engine = await host.load(pluginBundle, { entryPoints: ['search', 'getDetails', 'getDownload'] });
    try {
      const dl = (await engine.call('getDownload', ['56'])) as { files: Array<{ url: string; sizeBytes: number }> };
      return dl.files.map((f) => ({ name: decodeURIComponent(f.url.split('/').pop() as string), size: f.sizeBytes }));
    } finally {
      await engine.dispose();
    }
  }

  const infoHash = infoHashOf(TORRENT) as string;
  const torrentFixture = (): Fixture[] => inline([{ url: TORRENT_URL, response: { status: 200, body: { base64: TORRENT.toString('base64') } } }]);
  const link = (name: string, region = 'weur') => `https://nexus-1.${region}.tb-cdn.st/dl/${name}?token=${KEY}`;
  const ok200 = (data: unknown) => json(200, { success: true, error: null, detail: 'ok', data });

  const stateItem = (files: Array<{ name: string; size: number }>, present: boolean, extra: Record<string, unknown> = {}) => ({
    id: 4201,
    hash: infoHash,
    name: ITEM,
    size: 1,
    progress: present ? 1 : 0.42,
    download_state: present ? 'completed' : 'downloading',
    download_finished: present,
    download_present: present,
    files: present ? files.map((f, i) => ({ id: i + 1, short_name: f.name, name: `${ITEM}/${f.name}`, size: f.size, mimetype: 'audio/mpeg', md5: '' })) : [],
    ...extra,
  });

  interface Setup {
    find?: unknown[];
    cached?: boolean;
    /** The files `checkcached` lists for a cached copy (empty when absent, as in the probe). */
    cachedFiles?: (files: Array<{ name: string; size: number }>) => Array<{ name: string; size: number }>;
    item?: (files: Array<{ name: string; size: number }>) => unknown;
    links?: (name: string) => string;
    stored?: { id: string; at: number };
  }

  async function run(setup: Setup = {}) {
    const files = await archiveFiles();
    const entries: Parameters<typeof inline>[0] = [
      { url: `${API}/mylist?bypass_cache=true`, response: ok200(setup.find ?? []) },
      { url: `${API}/checkcached?hash=${infoHash}&format=list&list_files=true`, response: ok200(setup.cached ? [{ hash: infoHash, name: ITEM, size: 1, files: (setup.cachedFiles?.(files) ?? []).map((f, i) => ({ id: i, name: `${ITEM}/${f.name}`, size: f.size, short_name: f.name, mimetype: f.name.endsWith('.zip') ? 'application/zip' : 'audio/mpeg', opensubtitles_hash: null })) }] : []) },
      { method: 'POST', url: `${API}/createtorrent`, response: ok200({ torrent_id: 4201, hash: infoHash }) },
      { url: `${API}/myitem?id=4201&bypass_cache=true`, response: ok200((setup.item ?? ((f) => stateItem(f, true)))(files)) },
      {
        method: 'POST',
        url: `${API}/requestdl/batch?token=${KEY}&torrent_id=4201&redirect=false`,
        response: ok200(files.map((f, i) => ({ file_id: i + 1, success: true, url: (setup.links ?? link)(f.name), error: null }))),
      },
    ];
    const logs: unknown[] = [];
    const clock = new MockClock();
    const host = new MockHost({ manifest: MANIFEST, clock, fixtures: [...loadFixtureDir(join(DIR, 'fixtures')), ...torrentFixture(), ...inline(entries)], onLog: (e) => logs.push(e), settings: { downloadRoute: 'torbox', torboxApiKey: KEY } });
    if (setup.stored) await host.storage.set(`debrid.torbox.${ITEM}`, setup.stored);
    const engine = await host.load(pluginBundle, { entryPoints: ['search', 'getDetails', 'getDownload'] });
    open.push(engine);
    const errors: string[] = [];
    const download = async () => {
      try {
        return (await engine.call('getDownload', ['56'])) as { files: Array<{ url: string; sizeBytes: number; headers?: unknown }>; expiresAt?: string };
      } catch (e) {
        errors.push(String((e as Error).message));
        throw e;
      }
    };
    const requests = () => host.calls.filter((c) => c.member === 'fetch').map((c) => ({ url: String(c.args[0]), options: (c.args[1] ?? {}) as { headers?: Record<string, string> } }));
    /** The provider-side requests of the budget: the torrent fetch and every TorBox API request. */
    const providerRequests = () => requests().filter((r) => r.url.startsWith('https://api.torbox.app/') || r.url === TORRENT_URL);
    const clean = () => {
      expect(JSON.stringify(logs)).not.toContain(KEY);
      expect(JSON.stringify(host.calls.filter((c) => c.member.startsWith('storage.')))).not.toContain(KEY);
      for (const m of errors) expect(m).not.toContain(KEY);
    };
    return { files, download, requests, providerRequests, clean, host, errors, logs };
  }

  it('a new item the provider has not seen: 5 requests, stores the id, asks to come back in 30 seconds', async () => {
    const r = await run({ item: (f) => stateItem(f, false) });
    const error = await r.download().then(
      () => undefined,
      (e: unknown) => e as PluginFault,
    );
    expect(error?.thrown).toMatchObject({ code: 'rate-limited', retryAfterSeconds: 30 });
    expect(r.providerRequests().map((x) => x.url.replace(API, '').replace(TORRENT_URL, 'torrent').replace(/\?.*/, ''))).toEqual(['torrent', '/mylist', '/checkcached', '/createtorrent', '/myitem']);
    expect(await r.host.storage.get(`debrid.torbox.${ITEM}`)).toMatchObject({ id: '4201' });
    r.clean();
  });

  it('a ready item: 6 requests in all (torrent, find, cache, add, status with the files, links), none for the files', async () => {
    const r = await run({ cached: true });
    const dl = await r.download();
    expect(r.providerRequests()).toHaveLength(6);
    expect(dl.files).toHaveLength(12);
    expect(dl.files.map((f) => f.sizeBytes)).toEqual(r.files.map((f) => f.size));
    expect(dl.expiresAt).toBeDefined();
    r.clean();
  });

  it('asking again with the id stored: the status and the links only, 2 requests', async () => {
    const r = await run({ stored: { id: '4201', at: 0 } });
    await r.download();
    expect(r.providerRequests().map((x) => x.url.replace(API, '').replace(/\?.*/, ''))).toEqual(['/myitem', '/requestdl/batch']);
  });

  it('an item already in the account is found without adding', async () => {
    const r = await run({ find: [{ id: 4201, hash: infoHash }] });
    await r.download();
    expect(r.providerRequests().map((x) => x.url.replace(API, '').replace(TORRENT_URL, 'torrent').replace(/\?.*/, ''))).toEqual(['torrent', '/mylist', '/myitem', '/requestdl/batch']);
  });

  it('key rules: only api.torbox.app receives it, no descriptor URL is on api.torbox.app, no file has headers', async () => {
    const r = await run();
    const dl = await r.download();
    const carrying = r.requests().filter(carriesKey);
    expect(carrying.length).toBeGreaterThan(0);
    for (const f of carrying) expect(new URL(f.url).host).toBe('api.torbox.app');
    for (const f of r.requests().filter((x) => /archive\.org|librivox\.org/.test(x.url))) {
      expect(carriesKey(f)).toBe(false);
    }
    for (const f of dl.files) {
      expect(new URL(f.url).host).not.toBe('api.torbox.app');
      expect(new URL(f.url).host.endsWith('.tb-cdn.st')).toBe(true);
      expect(f.headers).toBeUndefined();
    }
    r.clean();
  });

  it('an error answer never puts the key in the thrown message', async () => {
    const r = await run({ item: () => ({ ...stateItem([], false), download_state: 'failed' }) });
    const error = await r.download().then(
      () => undefined,
      (e: unknown) => e as PluginFault,
    );
    expect(error?.thrown).toMatchObject({ code: 'network' });
    r.clean();
  });

  describe('a copy offered only as one archive (DBR-603)', () => {
    const ZIP = { name: `${ITEM}.zip`, size: 2029643214 };
    const zipItem = () => ({ ...stateItem([], true), download_state: 'cached', files: [{ id: 0, md5: null, name: `${ITEM}/${ZIP.name}`, short_name: ZIP.name, size: ZIP.size, zipped: true, mimetype: 'application/zip' }] });
    const REASON = `TorBox offers this recording only as one archive file (${ZIP.name}), so its chapters cannot be downloaded separately; use the LibriVox (archive.org) route for this book`;
    const failure = async (r: Awaited<ReturnType<typeof run>>) =>
      r.download().then(
        () => undefined,
        (e: unknown) => e as PluginFault,
      );
    const route = (r: Awaited<ReturnType<typeof run>>) => r.providerRequests().map((x) => x.url.replace(API, '').replace(TORRENT_URL, 'torrent').replace(/\?.*/, ''));

    it("a cached copy that is one zip is refused before anything is added to the listener's account", async () => {
      const r = await run({ cached: true, cachedFiles: () => [ZIP] });
      const error = await failure(r);
      expect(error?.thrown).toMatchObject({ code: 'not-entitled', message: REASON });
      expect(route(r)).toEqual(['torrent', '/mylist', '/checkcached']);
      expect(await r.host.storage.get(`debrid.torbox.${ITEM}`)).toBeNull();
      expect(r.logs).toEqual([expect.objectContaining({ level: 'warn', message: REASON })]);
      r.clean();
    });

    it('an item already in the account as one zip fails with the same reason, logged, and asks for no link', async () => {
      const r = await run({ find: [{ id: 4201, hash: infoHash }], item: zipItem });
      const error = await failure(r);
      expect(error?.thrown).toMatchObject({ code: 'not-entitled', message: REASON });
      expect(route(r)).toEqual(['torrent', '/mylist', '/myitem']);
      expect(JSON.stringify(r.logs)).toContain(REASON);
      r.clean();
    });

    it('an item added by the plugin that comes back as one zip fails the same way on the next call', async () => {
      const r = await run({ stored: { id: '4201', at: 0 }, item: zipItem });
      expect((await failure(r))?.thrown).toMatchObject({ code: 'not-entitled', message: REASON });
      expect(route(r)).toEqual(['/myitem']);
    });

    it('a copy with none of the chapter files and no archive says so plainly', async () => {
      const r = await run({ item: () => stateItem([{ name: 'something_else.mp3', size: 5 }], true) });
      const error = await failure(r);
      expect(error?.thrown).toMatchObject({ code: 'not-entitled' });
      expect((error?.thrown as { message: string }).message).toBe(
        "TorBox's copy has none of this recording's chapter files, so its chapters cannot be downloaded separately; use the LibriVox (archive.org) route for this book",
      );
      r.clean();
    });

    it('a cached copy listing the separate files is added and downloaded as before', async () => {
      const r = await run({ cached: true, cachedFiles: (files) => [...files, { name: `${ITEM}_01_128kb.mp3`, size: 9 }] });
      const dl = await r.download();
      expect(dl.files).toHaveLength(12);
      expect(route(r)).toEqual(['torrent', '/mylist', '/checkcached', '/createtorrent', '/myitem', '/requestdl/batch']);
      expect(r.logs).toEqual([]);
    });

    it('one chapter present but another missing keeps the "lacks the file" reason, not the archive one', async () => {
      const r = await run({ item: (files) => stateItem(files.slice(1), true) });
      const error = await failure(r);
      expect(error?.thrown).toMatchObject({ code: 'not-entitled' });
      expect((error?.thrown as { message: string }).message).toContain("TorBox's copy lacks the file");
    });
  });
});
