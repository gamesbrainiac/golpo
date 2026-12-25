// getDownload of the mock store plugin (REF-510), run in the SDK's MockHost with the recorded fixtures: no network.
// Recorded (licence.json, details.json): sessions download, not-owned, key-logs, resume (two licences, a second
// apart), quality. Synthetic inline fixtures (not recorded): signed out, unknown title, 429, 503, 500-class and
// malformed licences, a file without a size, a licence for the UK marketplace.
import { readdirSync, readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeAll, describe, expect, it } from 'vitest';
import { bundlePlugin, type Fixture, type HarnessEngine, MockClock, MockHost, parseFixtureFile, PluginFault } from '@golpoaudio/plugin-sdk';
import { STORAGE_KEYS } from '../src/keys.js';

const DIR = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const MANIFEST = JSON.parse(readFileSync(join(DIR, 'manifest.json'), 'utf8'));
const FIXTURES = join(DIR, 'fixtures');
const STORE = 'https://mock-store.golpo.test';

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

const recorded = (): Fixture[] =>
  readdirSync(FIXTURES)
    .filter((f) => f.endsWith('.json'))
    .flatMap((f) => parseFixtureFile(readFileSync(join(FIXTURES, f), 'utf8'), f));
const licenceBody = (session: string): any =>
  (JSON.parse(readFileSync(join(FIXTURES, 'licence.json'), 'utf8')) as any).fixtures.find(
    (f: any) => f.request.headers?.authorization === 'Bearer access-' + session && f.response.status === 200,
  ).response.body.json;

interface Entry {
  path: string;
  bearer?: string;
  status: number;
  headers?: Record<string, string>;
  body?: unknown;
}
const inline = (entries: Entry[]): Fixture[] =>
  parseFixtureFile(
    JSON.stringify({
      format: 1,
      fixtures: entries.map((e) => ({
        request: { method: 'GET', url: STORE + e.path, ...(e.bearer === undefined ? {} : { headers: { authorization: 'Bearer ' + e.bearer } }) },
        response: { status: e.status, headers: { 'content-type': 'application/json', ...(e.headers ?? {}) }, body: { json: e.body ?? {} } },
      })),
    }),
    'inline',
  );

async function start(opts: { session?: string; settings?: Record<string, string>; fixtures?: Fixture[] } = {}) {
  const clock = new MockClock();
  const logs: unknown[] = [];
  const host = new MockHost({ manifest: MANIFEST, clock, fixtures: opts.fixtures ?? recorded(), onLog: (e: unknown) => logs.push(e) });
  if (opts.session !== undefined) {
    host.secureStorage!.seed({
      [STORAGE_KEYS.accessToken]: 'access-' + opts.session,
      [STORAGE_KEYS.refreshToken]: 'refresh-' + opts.session,
      [STORAGE_KEYS.accessExpiresAt]: String(clock.now() + 600_000),
    });
  }
  if (opts.settings !== undefined) host.settings!.setValues(opts.settings);
  const engine = await host.load(bundle, { entryPoints: ['getDownload'] });
  open.push(engine);
  const requests = () => host.fetch!.requests.map((r) => `${r.method} ${r.url}`);
  return { host, engine, clock, logs, requests };
}

async function fault(promise: Promise<unknown>) {
  const error = await promise.then(
    () => undefined,
    (e: unknown) => e,
  );
  expect(error).toBeInstanceOf(PluginFault);
  const t = (error as PluginFault).thrown as { code?: string; reason?: string; message?: string; retryAfterSeconds?: number } | undefined;
  return { code: t?.code, reason: t?.reason, retryAfterSeconds: t?.retryAfterSeconds, message: String(t?.message ?? (error as PluginFault).detail ?? ''), text: String(error) };
}

const goodFile = (i: number, over: Record<string, unknown> = {}) => ({
  chapterIndex: i,
  quality: 'high',
  url: `/v1/downloads/pur_x/high/${i + 1}?expires=1&sig=SECRETSIG${i}`,
  mimeType: 'audio/mpeg',
  sizeBytes: 1000 + i,
  sha256: 'ab'.repeat(32),
  iv: 'lnHfQQIAAAAAAAAAAAAAAA==',
  ...over,
});
const KEY = 'ERERERERERERERERERERERERERERERERERERERERERE=';
const syntheticLicence = (over: Record<string, unknown> = {}) => ({
  scheme: 'aes-256-ctr',
  key: KEY,
  perFile: true,
  quality: 'high',
  titleId: 'dracula',
  expiresAt: '2026-01-01T00:10:00.000Z',
  files: [goodFile(0), goodFile(1)],
  ...over,
});
const synthetic = (licence: Entry) => [...recorded().filter((f) => f.request.url.includes('/v1/titles/dracula?')), ...inline([licence])];
const LICENCE_PATH = '/v1/titles/dracula/licence?quality=high';

describe('getDownload', () => {
  it('owned title: files in chapter order with sizes, digests, types and IVs, chapters, key and expiry from the licence', async () => {
    const t = await start({ session: 'download' });
    const d = (await t.engine.call('getDownload', ['dracula'])) as any;
    const licence = licenceBody('download');
    expect(d.files).toHaveLength(licence.files.length);
    d.files.forEach((f: any, i: number) => {
      const l = licence.files[i];
      expect(f).toEqual({ url: STORE + l.url, sizeBytes: l.sizeBytes, mimeType: l.mimeType, sha256: l.sha256, iv: l.iv });
    });
    expect(d.chapters).toHaveLength(d.files.length);
    expect(d.chapters[0]).toMatchObject({ title: 'Chapter 1', durationSeconds: 6 });
    expect(d.contentKey).toEqual({ scheme: 'aes-256-ctr', key: licence.key, perFile: true });
    expect(d.expiresAt).toBe(licence.expiresAt);
    // Never fetches a file, never caches anything.
    expect(t.requests().every((r) => !r.includes('/v1/downloads/'))).toBe(true);
    expect(t.requests()[0]).toBe(`GET ${STORE}/v1/titles/dracula/licence?quality=high`);
    expect(JSON.stringify(t.host.storage!.snapshot())).not.toContain(licence.key);
  });

  it('the quality comes from the setting and the licence request asks for it', async () => {
    const t = await start({ session: 'quality', settings: { quality: 'standard' } });
    const d = (await t.engine.call('getDownload', ['dracula'])) as any;
    expect(t.requests()[0]).toContain('licence?quality=standard');
    expect(d.files[0].sizeBytes).not.toBe(licenceBody('quality').files[0].sizeBytes);
  });

  it('every call asks for a current licence: after expiry the URLs are new, the key and IVs the same, the expiry later', async () => {
    const t = await start({ session: 'resume' });
    const first = (await t.engine.call('getDownload', ['dracula'])) as any;
    t.clock.set(Date.parse(first.expiresAt) + 1000);
    t.host.secureStorage!.seed({ [STORAGE_KEYS.accessExpiresAt]: String(t.clock.now() + 600_000) }); // the access token outlives the URLs
    const second = (await t.engine.call('getDownload', ['dracula'])) as any;
    expect(t.requests().filter((r) => r.includes('/licence'))).toHaveLength(2);
    second.files.forEach((f: any, i: number) => {
      expect(f.url).not.toBe(first.files[i].url);
      expect(f.iv).toBe(first.files[i].iv);
    });
    expect(second.contentKey).toEqual(first.contentKey);
    expect(Date.parse(second.expiresAt)).toBeGreaterThan(Date.parse(first.expiresAt));
  });

  it('not owned: not-entitled without a reason and no descriptor', async () => {
    const t = await start({ session: 'not-owned' });
    const f = await fault(t.engine.call('getDownload', ['moby-dick']));
    expect([f.code, f.reason]).toEqual(['not-entitled', undefined]);
  });

  it('unknown title: not-entitled with reason not-found', async () => {
    const t = await start({ session: 'x', fixtures: inline([{ path: '/v1/titles/nope/licence?quality=high', bearer: 'access-x', status: 404, body: { error: 'title-not-found' } }]) });
    const f = await fault(t.engine.call('getDownload', ['nope']));
    expect([f.code, f.reason]).toEqual(['not-entitled', 'not-found']);
  });

  it('signed out: auth-required and no request', async () => {
    const t = await start();
    const f = await fault(t.engine.call('getDownload', ['dracula']));
    expect([f.code, f.reason]).toEqual(['auth-required', undefined]);
    expect(t.requests()).toEqual([]);
  });

  it('429 is rate-limited with Retry-After; 503, other statuses and unreadable licences are network without a reason', async () => {
    const run = async (licence: Entry) => fault((await start({ session: 'x', fixtures: synthetic(licence) })).engine.call('getDownload', ['dracula']));
    const at = (status: number, extra: Partial<Entry> = {}): Entry => ({ path: LICENCE_PATH, bearer: 'access-x', status, ...extra });
    const limited = await run(at(429, { headers: { 'retry-after': '30' } }));
    expect([limited.code, limited.reason, limited.retryAfterSeconds]).toEqual(['rate-limited', undefined, 30]);
    for (const e of [at(503), at(418), at(200, { body: { nonsense: true } })]) {
      const f = await run(e);
      expect([f.code, f.reason]).toEqual(['network', undefined]);
    }
  });

  it('an incomplete or malformed licence is network: no key, bad key length, bad IV, no files, bad digest, foreign host, no expiry, other scheme', async () => {
    const bad: Record<string, unknown>[] = [
      { key: undefined },
      { key: 'AAAA' },
      { key: KEY.slice(0, 43) + 'B' }, // not canonical
      { files: [goodFile(0, { iv: undefined })] },
      { files: [goodFile(0, { iv: 'AAAA' })] },
      { files: [] },
      { files: [goodFile(0, { sha256: 'xyz' })] },
      { files: [goodFile(0, { url: 'https://evil.example/x' })] },
      { files: [goodFile(0, { url: 'http://mock-store.golpo.test/x' })] },
      { files: [goodFile(0), goodFile(1, { url: goodFile(0).url })] },
      { files: [goodFile(0, { mimeType: undefined })] },
      { expiresAt: 'tomorrow' },
      { scheme: 'aes-128-ctr' },
      { perFile: false },
    ];
    for (const over of bad) {
      const t = await start({ session: 'x', fixtures: synthetic({ path: LICENCE_PATH, bearer: 'access-x', status: 200, body: syntheticLicence(over) }) });
      const f = await fault(t.engine.call('getDownload', ['dracula']));
      expect([f.code, f.reason], JSON.stringify(over)).toEqual(['network', undefined]);
    }
  });

  it('a file of unknown size is not downloadable: not-entitled without a reason, no descriptor', async () => {
    for (const sizeBytes of [undefined, null, 0, 1.5]) {
      const body = syntheticLicence({ files: [goodFile(0), goodFile(1, { sizeBytes })] });
      const t = await start({ session: 'x', fixtures: synthetic({ path: LICENCE_PATH, bearer: 'access-x', status: 200, body }) });
      const f = await fault(t.engine.call('getDownload', ['dracula']));
      expect([f.code, f.reason], String(sizeBytes)).toEqual(['not-entitled', undefined]);
      expect(f.message).toMatch(/size/);
    }
  });

  it('files come back in chapter order and a licence without a digest gives files without sha256', async () => {
    const body = syntheticLicence({ files: [goodFile(1, { sha256: undefined }), goodFile(0, { sha256: undefined })] });
    const t = await start({ session: 'x', fixtures: synthetic({ path: LICENCE_PATH, bearer: 'access-x', status: 200, body }) });
    const d = (await t.engine.call('getDownload', ['dracula'])) as any;
    expect(d.files.map((f: any) => f.sizeBytes)).toEqual([1000, 1001]);
    expect(d.files.every((f: any) => !('sha256' in f))).toBe(true);
    expect(d.chapters).toEqual([{ title: 'Chapter 1' }, { title: 'Chapter 2' }]); // the title has more chapters: generic names
  });

  it('key-free: no log entry and no error message holds the key, an IV, a token or a signed URL query', async () => {
    const secrets = (licence: any, session: string): string[] => [
      licence.key,
      Buffer.from(licence.key, 'base64').toString('hex'),
      ...licence.files.flatMap((f: any) => [f.iv, Buffer.from(f.iv, 'base64').toString('hex'), new URL(STORE + f.url).search.slice(1), 'sig=']),
      'access-' + session,
      'refresh-' + session,
    ];
    // success
    const ok = await start({ session: 'key-logs' });
    await ok.engine.call('getDownload', ['dracula']);
    for (const s of secrets(licenceBody('key-logs'), 'key-logs')) expect(JSON.stringify(ok.logs)).not.toContain(s);
    // failures, with the key in the body of the licence the plugin rejects
    const cases: [Entry, Record<string, unknown>?][] = [
      [{ path: LICENCE_PATH, bearer: 'access-x', status: 200, body: syntheticLicence({ files: [goodFile(0, { sizeBytes: undefined })] }) }],
      [{ path: LICENCE_PATH, bearer: 'access-x', status: 200, body: syntheticLicence({ files: [goodFile(0, { sha256: 'bad' })] }) }],
      [{ path: LICENCE_PATH, bearer: 'access-x', status: 200, body: syntheticLicence({ expiresAt: 'x' }) }],
      [{ path: LICENCE_PATH, bearer: 'access-x', status: 503 }],
      [{ path: LICENCE_PATH, bearer: 'access-x', status: 429, headers: { 'retry-after': '3' } }],
      [{ path: LICENCE_PATH, bearer: 'access-x', status: 403, body: { error: 'not-entitled' } }],
    ];
    for (const [entry] of cases) {
      const t = await start({ session: 'x', fixtures: synthetic(entry) });
      const f = await fault(t.engine.call('getDownload', ['dracula']));
      const licence = syntheticLicence();
      const all = [KEY, ...licence.files.flatMap((x) => [x.iv, 'SECRETSIG', 'sig=', 'expires=']), 'access-x', 'refresh-x'];
      for (const s of all) {
        expect(f.message).not.toContain(s);
        expect(f.text).not.toContain(s);
        expect(JSON.stringify(t.logs)).not.toContain(s);
      }
    }
  });
});
