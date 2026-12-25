// Tests of the worked example, run in the SDK harness with the recorded fixtures. The plugin is bundled as
// `golpo-plugin build` does it, without writing a file, and the network is never used.
import { readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeAll, describe, expect, it } from 'vitest';
import { type Fixture, type HarnessEngine, MockHost, PluginFault, bundlePlugin, parseFixtureFile } from '@golpoaudio/plugin-sdk';

const DIR = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const MANIFEST = JSON.parse(readFileSync(join(DIR, 'manifest.json'), 'utf8')) as { permissions: { network: string[] } };
const URL_ = 'https://sync.example.org/v1/progress';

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

interface Entry {
  bookId: string;
  positionSeconds: number;
  finished: boolean;
  updatedAt: string;
}

/** A plugin loaded with the recorded fixtures, or with `inline` fixtures. */
async function session(inline?: Fixture[]) {
  const host = new MockHost({ manifest: MANIFEST, ...(inline === undefined ? { fixturesDir: join(DIR, 'fixtures') } : { fixtures: inline }) });
  const engine = await host.load(bundle, { entryPoints: ['pushProgress', 'pullProgress'] });
  open.push(engine);
  return {
    push: (entries: Entry[]) => engine.call('pushProgress', [entries]) as Promise<{ accepted: number }>,
    pull: (since: string | null) => engine.call('pullProgress', [since]) as Promise<Entry[]>,
    requests: () => host.calls.filter((c) => c.member === 'fetch').map((c) => `${(c.args[1] as { method?: string } | undefined)?.method ?? 'GET'} ${String(c.args[0])}`),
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

/** A single recorded answer for a request, or a failure such as `offline`. */
const inline = (method: string, url: string, answer: { status: number; headers?: Record<string, string> } | { failure: string }): Fixture[] =>
  parseFixtureFile(
    JSON.stringify({ format: 1, fixtures: [{ request: { method, url }, ...('failure' in answer ? { failure: { reason: answer.failure } } : { response: { status: answer.status, headers: answer.headers ?? {}, body: 'busy' } }) }] }),
    'inline',
  );

const entry = (bookId: string, positionSeconds: number, finished: boolean, updatedAt: string): Entry => ({ bookId, positionSeconds, finished, updatedAt });

describe('pullProgress', () => {
  it('asks for everything when since is null and maps the service items to entries', async () => {
    const s = await session();
    expect(await s.pull(null)).toEqual([
      entry('dune', 600, false, '2025-12-17T19:33:20.000Z'),
      entry('emma', 40000, true, '2025-12-30T13:06:40.000Z'),
    ]);
    expect(s.requests()).toEqual([`GET ${URL_}`]);
  });

  it('drops a service item whose position the host would refuse, and keeps the others', async () => {
    const s = await session();
    expect((await s.pull(null)).map((e) => e.bookId)).not.toContain('broken');
  });

  it('sends the since time encoded in the query', async () => {
    const s = await session();
    expect(await s.pull('2025-12-31T00:00:00.000Z')).toEqual([entry('dune', 700, false, '2025-12-31T16:53:20.000Z')]);
    expect(s.requests()).toEqual([`GET ${URL_}?since=2025-12-31T00%3A00%3A00.000Z`]);
  });

  it('returns an empty list when nothing changed', async () => {
    const s = await session();
    expect(await s.pull('2026-01-02T00:00:00.000Z')).toEqual([]);
  });
});

describe('pushProgress', () => {
  it('sends the entries in the service format and returns how many were stored', async () => {
    const s = await session();
    expect(await s.push([entry('dune', 1234.5, false, '2026-01-01T00:00:00.000Z'), entry('emma', 40000, true, '2025-12-31T12:00:00.000Z')])).toEqual({ accepted: 2 });
    expect(s.requests()).toEqual([`PUT ${URL_}`]);
  });

  it('never claims more than it was given', async () => {
    const s = await session();
    expect(await s.push([entry('dune', 5, false, '2026-01-01T00:00:00.000Z')])).toEqual({ accepted: 1 });
  });
});

describe('failures', () => {
  it('reports a 429 as rate-limited with the Retry-After seconds', async () => {
    const s = await session();
    expect(await thrown(s.pull('2025-01-01T00:00:00.000Z'))).toMatchObject({ code: 'rate-limited', retryAfterSeconds: 30 });
  });

  it('waits 60 seconds when a 503 names no Retry-After', async () => {
    const s = await session(inline('GET', URL_, { status: 503 }));
    expect(await thrown(s.pull(null))).toMatchObject({ code: 'rate-limited', retryAfterSeconds: 60 });
  });

  it('reports any other failed answer as network, with the status in the message', async () => {
    const s = await session();
    expect(await thrown(s.push([entry('broken', 1, false, '2026-01-01T00:00:00.000Z')]))).toMatchObject({ code: 'network', message: expect.stringContaining('HTTP 500') });
  });

  it('lets the offline failure of host.fetch through with its reason', async () => {
    const s = await session(inline('GET', URL_, { failure: 'offline' }));
    expect(await thrown(s.pull(null))).toMatchObject({ code: 'network', reason: 'offline' });
  });
});
