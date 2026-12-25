// The Premiumize provider (DBR-406) on the scrubbed fixtures, one operation at a time (test/support/premiumize-entry.ts).
// No network, only the placeholder key TEST-KEY.
import { readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeAll, describe, expect, it } from 'vitest';
import { bundlePlugin, type Fixture, type HarnessEngine, MockHost, parseFixtureFile, PluginFault } from '@golpoaudio/plugin-sdk';

const DIR = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const MANIFEST = JSON.parse(readFileSync(join(DIR, 'manifest.json'), 'utf8')) as { permissions: { network: string[] } };
const KEY = 'TEST-KEY';
const HASH = '1111111111222222222233333333334444444444';
const API = 'https://www.premiumize.me/api';
const TORRENT = Buffer.from('d8:announce3:foo4:infod6:lengthi5e4:name1:x12:piece lengthi16e6:pieces20:AAAAAAAAAAAAAAAAAAAAee');

let bundle: string;
beforeAll(async () => {
  const built = await bundlePlugin({ projectDir: DIR, entry: join(DIR, 'test/support/premiumize-entry.ts') });
  expect(built.problems).toEqual([]);
  bundle = built.code ?? '';
});

const open: HarnessEngine[] = [];
afterEach(async () => {
  for (const engine of open.splice(0)) await engine.dispose();
});

const fixtureFile = (name: string): Fixture[] => parseFixtureFile(readFileSync(join(DIR, 'fixtures/debrid', `${name}.json`), 'utf8'), name);

/** An inline answer (HTTP status, body) for a method and path under the API. */
const inline = (method: string, path: string, status: number, body: unknown, headers: Record<string, string> = {}): Fixture[] =>
  parseFixtureFile(
    JSON.stringify({ format: 1, fixtures: [{ request: { method, url: `${API}/${path}` }, response: { status, headers: { 'content-type': 'application/json', ...headers }, body: { json: body } } }] }),
    'inline',
  );

async function session(files: string[], extra: Fixture[] = []) {
  const logs: unknown[] = [];
  const host = new MockHost({ manifest: MANIFEST, fixtures: [...files.flatMap(fixtureFile), ...extra], onLog: (e) => logs.push(e) });
  const engine = await host.load(bundle, { entryPoints: ['search', 'getDetails', 'getDownload'] });
  open.push(engine);
  const errors: string[] = [];
  const run = async (command: Record<string, unknown>): Promise<any> => {
    try {
      return await engine.call('getDownload', [JSON.stringify(command)]);
    } catch (e) {
      errors.push((e as Error).message);
      throw e;
    }
  };
  const fetches = () => host.calls.filter((c) => c.member === 'fetch').map((c) => ({ url: String(c.args[0]), options: (c.args[1] ?? {}) as { headers?: Record<string, string>; body?: unknown } }));
  /** The key must be in no log entry, no storage write and no error message. */
  const noKeyLeaks = () => {
    expect(JSON.stringify(logs)).not.toContain(KEY);
    expect(JSON.stringify(host.calls.filter((c) => c.member.startsWith('storage.')))).not.toContain(KEY);
    for (const m of errors) expect(m).not.toContain(KEY);
  };
  return { host, run, fetches, noKeyLeaks, errors };
}

const thrown = async (promise: Promise<unknown>): Promise<PluginFault> => {
  const error = await promise.then(
    () => undefined,
    (e: unknown) => e,
  );
  expect(error).toBeInstanceOf(PluginFault);
  return error as PluginFault;
};
const codeOf = (f: PluginFault) => ((f.thrown ?? {}) as { code?: string }).code ?? f.code;

describe('requests', () => {
  it('sends the Bearer header only to www.premiumize.me, and never the key in a URL', async () => {
    const s = await session(['premiumize-cache-miss', 'premiumize-status-finished', 'premiumize-files', 'premiumize-add']);
    await s.run({ op: 'isCached', hash: HASH });
    await s.run({ op: 'add', hash: HASH, torrent: TORRENT.toString('base64') });
    await s.run({ op: 'status', id: 'TEST-TRANSFER-1' });
    await s.run({ op: 'filesAndLinks', id: 'TEST-TRANSFER-1' });
    for (const f of s.fetches()) {
      expect(new URL(f.url).host).toBe('www.premiumize.me');
      expect(f.options.headers?.['authorization']).toBe(`Bearer ${KEY}`);
      expect(f.url).not.toContain(KEY);
    }
    s.noKeyLeaks();
  });
});

describe('cache/check', () => {
  it('is false on a miss and true on a hit, asked by magnet', async () => {
    const miss = await session(['premiumize-cache-miss']);
    expect(await miss.run({ op: 'isCached', hash: HASH })).toBe(false);
    const hit = await session(['premiumize-cache-hit']);
    expect(await hit.run({ op: 'isCached', hash: HASH })).toBe(true);
    expect(hit.fetches()).toHaveLength(1);
  });
  it('a list of the wrong length is a network error', async () => {
    const s = await session([], inline('POST', 'cache/check', 200, { status: 'success', response: [] }));
    expect(codeOf(await thrown(s.run({ op: 'isCached', hash: HASH })))).toBe('network');
  });
});

describe('transfer/create', () => {
  it('uploads the torrent as one multipart file field and returns the id', async () => {
    const s = await session(['premiumize-add']);
    expect(await s.run({ op: 'add', hash: HASH, torrent: TORRENT.toString('base64') })).toBe('TEST-TRANSFER-1');
    const [call] = s.fetches();
    const headers = call?.options.headers ?? {};
    const boundary = /^multipart\/form-data; boundary=(.+)$/.exec(headers['content-type'] ?? '')?.[1];
    expect(boundary).toBeDefined();
    const body = Buffer.from((call?.options.body as { base64: string }).base64, 'base64');
    expect(body.indexOf(TORRENT)).toBeGreaterThan(0);
    const text = body.toString('latin1');
    expect(text.startsWith(`--${boundary}\r\nContent-Disposition: form-data; name="file"; filename="item.torrent"\r\n`)).toBe(true);
    expect(text.endsWith(`\r\n--${boundary}--\r\n`)).toBe(true);
  });
});

describe('transfer/list', () => {
  const status = async (file: string, id = 'TEST-TRANSFER-1') => (await session([file])).run({ op: 'status', id });
  it('maps running, copying, finished and error', async () => {
    expect(await status('premiumize-status-running')).toMatchObject({ state: 'running', percent: 40 });
    expect(await status('premiumize-status-copying')).toMatchObject({ state: 'running', percent: 90 });
    expect(await status('premiumize-status-finished')).toEqual({ state: 'ready' });
    expect(await status('premiumize-status-error')).toMatchObject({ state: 'failed' });
  });
  it('is missing for an id the provider does not list', async () => {
    expect(await status('premiumize-status-finished', 'TEST-OTHER')).toEqual({ state: 'missing' });
  });
  it('finds a transfer added by magnet by its info hash, and none otherwise', async () => {
    const s = await session(['premiumize-status-running']);
    expect(await s.run({ op: 'find', hash: HASH })).toBe('TEST-TRANSFER-1');
    expect(await s.run({ op: 'find', hash: '9'.repeat(40) })).toBeNull();
  });
});

describe('folder/list', () => {
  it('lists names and sizes and returns the links with one transfer list and one folder list', async () => {
    const s = await session(['premiumize-status-finished', 'premiumize-files']);
    const { files, links } = await s.run({ op: 'readyFlow', id: 'TEST-TRANSFER-1' });
    expect(files).toEqual([
      { name: 'beacon_test_librivox_01_64kb.mp3', size: 1048576 },
      { name: 'beacon_test_librivox_02_64kb.mp3', size: 2097152 },
      { name: 'beacon_test_librivox_03_64kb.mp3', size: 3145728 },
    ]);
    expect(links).toHaveLength(3);
    // status: 1 request; files and links share one folder list: 1 more.
    expect(s.fetches().map((f) => new URL(f.url).pathname)).toEqual(['/api/transfer/list', '/api/folder/list']);
  });
  it('no descriptor URL contains the key or is on www.premiumize.me', async () => {
    const s = await session(['premiumize-status-finished', 'premiumize-files']);
    const { links } = await s.run({ op: 'filesAndLinks', id: 'TEST-TRANSFER-1' });
    for (const link of links as string[]) {
      expect(link).not.toContain(KEY);
      expect(new URL(link).host).toBe('0-cdn2-ovh-fra.energycdn.com');
    }
    s.noKeyLeaks();
  });
  it('a folder answer of the wrong shape is a network error', async () => {
    const s = await session(['premiumize-status-finished'], inline('GET', 'folder/list?id=TEST-FOLDER-1', 200, { status: 'success', content: 'nope' }));
    expect(codeOf(await thrown(s.run({ op: 'filesAndLinks', id: 'TEST-TRANSFER-1' })))).toBe('network');
  });
});

describe('error mapping by code', () => {
  const listError = (status: number, body: unknown, headers?: Record<string, string>) => inline('GET', 'transfer/list', status, body, headers);

  it('authentication_failed is auth-required, named for Premiumize', async () => {
    const s = await session([], listError(200, { status: 'error', message: 'Not logged in.', code: 'authentication_failed' }));
    const f = await thrown(s.run({ op: 'status', id: 'x' }));
    expect(codeOf(f)).toBe('auth-required');
    expect(f.message).toContain('Premiumize did not accept the API key');
    s.noKeyLeaks();
  });
  it('account_limit_reached is not-entitled and says the account limit is reached', async () => {
    const s = await session(['premiumize-add-quota']);
    const f = await thrown(s.run({ op: 'add', hash: HASH, torrent: TORRENT.toString('base64') }));
    expect(codeOf(f)).toBe('not-entitled');
    expect(f.message).toContain('Premiumize account limit is reached');
  });
  it('rate_limit_reached is rate-limited, 30 seconds without Retry-After', async () => {
    const s = await session(['premiumize-add-rate-limited']);
    const f = await thrown(s.run({ op: 'add', hash: HASH, torrent: TORRENT.toString('base64') }));
    expect(codeOf(f)).toBe('rate-limited');
    expect(((f.thrown ?? {}) as { retryAfterSeconds?: number }).retryAfterSeconds).toBe(30);
  });
  it('HTTP 429 uses Retry-After', async () => {
    const s = await session([], listError(429, {}, { 'retry-after': '45' }));
    const f = await thrown(s.run({ op: 'status', id: 'x' }));
    expect(codeOf(f)).toBe('rate-limited');
    expect(((f.thrown ?? {}) as { retryAfterSeconds?: number }).retryAfterSeconds).toBe(45);
  });
  it('transient_error, an unknown code, a 5xx and a wrong-shaped answer are network', async () => {
    for (const [status, body] of [
      [200, { status: 'error', message: 'x', code: 'transient_error' }],
      [200, { status: 'error', message: 'x', code: 'something_new' }],
      [502, { status: 'error', message: 'Bad gateway.' }],
      [200, { status: 'success', transfers: 'nope' }],
      [200, ['not', 'an', 'object']],
    ] as const) {
      const s = await session([], listError(status, body));
      expect(codeOf(await thrown(s.run({ op: 'status', id: 'x' })))).toBe('network');
      s.noKeyLeaks();
    }
  });
  it('a server error on the folder list is network', async () => {
    const s = await session([], [
      ...inline('GET', 'transfer/list', 200, { status: 'success', transfers: [{ id: 'T', status: 'finished', folder_id: 'TEST-FOLDER-5XX' }] }),
      ...fixtureFile('premiumize-server-error'),
    ]);
    expect(codeOf(await thrown(s.run({ op: 'filesAndLinks', id: 'T' })))).toBe('network');
  });
  it('a key that the answer echoes in a message never reaches the error', async () => {
    const s = await session([], listError(200, { status: 'error', message: `bad ${KEY}`, code: 'authentication_failed' }));
    await thrown(s.run({ op: 'status', id: 'x' }));
    s.noKeyLeaks();
  });
});
