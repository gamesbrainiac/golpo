// Tests of the worked example, run in the SDK harness with the recorded fixtures. The plugin is bundled as
// `golpo-plugin build` does it, without writing a file, and the network is never used.
import { readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeAll, describe, expect, it } from 'vitest';
import { type HarnessEngine, MockClock, MockHost, PluginFault, bundlePlugin, parseConformanceConfig, runConformance } from '@golpoaudio/plugin-sdk';

const DIR = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const MANIFEST = JSON.parse(readFileSync(join(DIR, 'manifest.json'), 'utf8')) as { permissions: { network: string[] } };

let bundle = '';
beforeAll(async () => {
  const built = await bundlePlugin({ projectDir: DIR, entry: join(DIR, 'src/index.ts') });
  expect(built.problems).toEqual([]);
  bundle = built.code ?? '';
});

const open: HarnessEngine[] = [];
afterEach(async () => {
  for (const engine of open.splice(0)) await engine.dispose();
});

interface File {
  url: string;
  sizeBytes: number;
  mimeType: string;
  iv?: string;
  sha256?: string;
}

interface Descriptor {
  files: File[];
  chapters?: { title: string; durationSeconds?: number }[];
  contentKey?: { scheme: string; key: string; perFile?: boolean; iv?: string };
  expiresAt?: string;
}

async function session() {
  const clock = new MockClock();
  const host = new MockHost({ manifest: MANIFEST, clock, fixturesDir: join(DIR, 'fixtures') });
  const engine = await host.load(bundle, { entryPoints: ['getDownload'] });
  open.push(engine);
  return {
    clock,
    host,
    download: (id: string) => engine.call('getDownload', [id]) as Promise<Descriptor>,
    urls: () => host.calls.filter((c) => c.member === 'fetch').map((c) => String(c.args[0])),
  };
}

/** What a call threw: the plugin's own error, as the host sees it. */
async function thrown(call: Promise<unknown>) {
  const error = await call.then(
    () => undefined,
    (e: unknown) => e,
  );
  expect(error).toBeInstanceOf(PluginFault);
  return (error as PluginFault).thrown;
}

const bytes = (base64: string): number => Buffer.from(base64, 'base64').length;

describe('the content key example', () => {
  it('content key: aes-256-ctr with a 32-byte key and a 16-byte IV for each file', async () => {
    const s = await session();
    const d = await s.download('dracula');
    expect(d.contentKey).toMatchObject({ scheme: 'aes-256-ctr', perFile: true });
    expect(d.contentKey?.iv).toBeUndefined();
    expect(bytes(d.contentKey?.key ?? '')).toBe(32);
    expect(d.files).toHaveLength(3);
    for (const file of d.files) {
      expect(bytes(file.iv ?? '')).toBe(16);
      expect(file.url).toMatch(/^https:\/\/cdn\.example\.org\//);
      expect(file.sizeBytes).toBeGreaterThanOrEqual(1);
      expect(file.mimeType).toBe('audio/mpeg');
    }
    expect(new Set(d.files.map((f) => f.iv)).size).toBe(3);
  });

  it('content key: the key and the IVs are never written to the log', async () => {
    const s = await session();
    const d = await s.download('dracula');
    const logged = JSON.stringify(s.host.calls.filter((c) => c.member !== 'fetch'));
    expect(logged).not.toContain(d.contentKey?.key);
    expect(JSON.stringify(s.host.calls.filter((c) => /log/i.test(String(c.member))))).not.toContain(d.files[0]?.iv);
  });

  it('keeps the order of the files and gives the chapters and the expiry', async () => {
    const s = await session();
    const d = await s.download('dracula');
    expect(d.files.map((f) => f.sizeBytes)).toEqual([1048576, 2097152, 524288]);
    expect(d.chapters).toEqual([
      { title: 'Chapter 1', durationSeconds: 900 },
      { title: 'Chapter 2', durationSeconds: 1800 },
      { title: 'Chapter 3', durationSeconds: 450 },
    ]);
    expect(d.expiresAt).toBe('2099-01-01T00:00:00.000Z');
  });
});

describe('the source conformance checks', () => {
  it('content key: the descriptor of the example passes every source conformance check', async () => {
    // The checks of `golpo-plugin test --conformance`, run on the bundle with the example's own conformance.json.
    const manifest = {
      id: 'org.example.booksource',
      version: { major: 0n, minor: 1n, patch: 0n },
      capabilities: ['source'],
      permissions: { network: MANIFEST.permissions.network, signInDomains: [] },
    } as unknown as Parameters<typeof runConformance>[0]['manifest'];
    const config = parseConformanceConfig(readFileSync(join(DIR, 'conformance.json'), 'utf8'));
    const report = await runConformance({ manifest, bundle }, { config, fixturesDir: join(DIR, 'fixtures') });
    const source = report.checks.filter((c) => c.capability === 'source');
    expect(source.map((c) => c.id).sort()).toEqual(['source.entry-points', 'source.error-taxonomy', 'source.fresh-descriptor', 'source.limits', 'source.result-shape']);
    expect(source.filter((c) => c.status !== 'pass').map((c) => `${c.id}: ${c.status} ${c.details.join(' ')}`)).toEqual([]);
    expect(source.flatMap((c) => c.warnings)).toEqual([]);
  });
});

describe('checksums', () => {
  it('passes a SHA-256 on only for the files whose licence has one', async () => {
    const s = await session();
    const d = await s.download('dracula');
    expect(d.files[0]?.sha256).toBe('3debbd98a7e698ba6fcb03dd81923e9deaefa5c7ee6a5ad207aefc6899ec2a33');
    expect(d.files[1]?.sha256).toMatch(/^[0-9a-f]{64}$/);
    expect('sha256' in (d.files[2] ?? {})).toBe(false);
  });
});

describe('a fresh licence on every call', () => {
  it('asks the store each time and keeps nothing in storage', async () => {
    const s = await session();
    await s.download('dracula');
    s.clock.advance(3_600_000);
    await s.download('dracula');
    expect(s.urls()).toEqual(['https://shop.example.org/api/titles/dracula/licence', 'https://shop.example.org/api/titles/dracula/licence']);
    expect(s.host.calls.filter((c) => /storage/i.test(String(c.member)))).toEqual([]);
  });
});

describe('failures', () => {
  it('reports a title the account does not own as not-entitled', async () => {
    const s = await session();
    const error = await thrown(s.download('forbidden'));
    expect(error).toMatchObject({ code: 'not-entitled' });
    expect(error?.reason).toBeUndefined();
  });

  it('reports an unknown title as not-entitled with the reason not-found, with no request for a bad id', async () => {
    const s = await session();
    expect(await thrown(s.download('missing'))).toMatchObject({ code: 'not-entitled', reason: 'not-found' });
    expect(await thrown(s.download('../x'))).toMatchObject({ code: 'not-entitled', reason: 'not-found' });
    expect(s.urls()).toHaveLength(1);
  });

  it('reports a file with no size as not-entitled', async () => {
    const s = await session();
    expect(await thrown(s.download('nosize'))).toMatchObject({ code: 'not-entitled' });
  });

  it('reports a 429 as rate-limited with the Retry-After seconds', async () => {
    const s = await session();
    expect(await thrown(s.download('busy'))).toMatchObject({ code: 'rate-limited', retryAfterSeconds: 30 });
  });

  it('reports a 5xx as network, with the status in the message', async () => {
    const s = await session();
    expect(await thrown(s.download('broken'))).toMatchObject({ code: 'network', message: expect.stringContaining('500') });
  });

  it('reports a key of the wrong length as network and does not put the key in the message', async () => {
    const s = await session();
    const error = await thrown(s.download('badkey'));
    expect(error).toMatchObject({ code: 'network' });
    expect(String(error?.message)).not.toContain('c2hvcnQ=');
  });
});
