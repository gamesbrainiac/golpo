// Request spacing, 429/503 mapping, the per-call cap, error mapping and the 10 minute cache of the LibriVox plugin
// (REF-205), run in the SDK's MockHost with its controllable clock and the recorded fixtures: no network.
import { readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeAll, describe, expect, it } from 'vitest';
import { bundlePlugin, type Fixture, type HarnessEngine, MockHost, MockClock, parseFixtureFile, PluginFault } from '@golpo/plugin-sdk';

const DIR = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const FIXTURES = join(DIR, 'fixtures');
const MANIFEST = JSON.parse(readFileSync(join(DIR, 'manifest.json'), 'utf8')) as { permissions: { network: string[] } };
const API = 'https://librivox.org/api/feed/audiobooks?format=json&extended=1&limit=20';
const MINUTE = 60_000;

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

interface Session {
  host: MockHost;
  clock: MockClock;
  /** Requests that reached `host.fetch` so far. */
  urls(): string[];
  /** One `search` call at the current time (the clock does not move). */
  search(text: string, page?: string | null): Promise<{ items: any[]; nextPage?: string }>;
  /** Moves the clock, then searches. */
  later(ms: number, text: string, page?: string | null): Promise<{ items: any[]; nextPage?: string }>;
}

async function session(inline?: Fixture[]): Promise<Session> {
  const clock = new MockClock();
  const host = new MockHost({
    manifest: MANIFEST,
    clock,
    ...(inline === undefined ? { fixturesDir: FIXTURES } : { fixtures: inline }),
  });
  const engine = await host.load(bundle, { entryPoints: ['search', 'getDetails', 'getDownload'] });
  open.push(engine);
  const search = async (text: string, page: string | null = null) => (await engine.call('search', [{ text }, page])) as never;
  return {
    host,
    clock,
    urls: () => host.calls.filter((c) => c.member === 'fetch').map((c) => String(c.args[0])),
    search,
    later: async (ms, text, page = null) => {
      clock.advance(ms);
      return search(text, page);
    },
  };
}

function answer(url: string, status: number, body: string | { json: unknown }, headers: Record<string, string> = {}): Fixture[] {
  return parseFixtureFile(
    JSON.stringify({
      format: 1,
      fixtures: [{ request: { method: 'GET', url }, response: { status, headers: { 'content-type': 'application/json', ...headers }, body } }],
    }),
    'inline',
  );
}

/** What the plugin threw: the code, reason and retry hint as the plugin set them. */
async function thrown(promise: Promise<unknown>): Promise<{ code?: string; reason?: string; retryAfterSeconds?: number; message?: string }> {
  const error = await promise.then(
    () => undefined,
    (e: unknown) => e,
  );
  expect(error).toBeInstanceOf(PluginFault);
  return (error as PluginFault).thrown ?? { code: (error as PluginFault).code };
}

const books = (n: number, from = 1) => Array.from({ length: n }, (_, i) => ({ id: String(from + i), title: `Book ${from + i}` }));

describe('429 and 503', () => {
  it('maps the recorded 429 to rate-limited with its Retry-After', async () => {
    const s = await session();
    expect(await thrown(s.search('rate-limited-30'))).toMatchObject({ code: 'rate-limited', retryAfterSeconds: 30 });
  });

  it.each([429, 503])('defaults to 60 seconds when a %i has no Retry-After', async (status) => {
    const s = await session(answer(`${API}&title=slow`, status, 'busy'));
    expect(await thrown(s.search('slow'))).toMatchObject({ code: 'rate-limited', retryAfterSeconds: 60 });
  });

  it('honours Retry-After on a 503', async () => {
    const s = await session(answer(`${API}&title=slow`, 503, 'busy', { 'retry-after': '7' }));
    expect(await thrown(s.search('slow'))).toMatchObject({ code: 'rate-limited', retryAfterSeconds: 7 });
  });

  it('reads an HTTP date and falls back to 60 for nonsense', async () => {
    const date = new Date(Date.UTC(2026, 0, 1, 0, 2, 0)).toUTCString();
    const s = await session(answer(`${API}&title=slow`, 429, 'x', { 'retry-after': date }));
    expect((await thrown(s.search('slow'))).retryAfterSeconds).toBe(120);
    const t = await session(answer(`${API}&title=slow`, 429, 'x', { 'retry-after': 'soon' }));
    expect((await thrown(t.search('slow'))).retryAfterSeconds).toBe(60);
  });

  it('does not cache a 429, so a later call asks again', async () => {
    const s = await session(answer(`${API}&title=slow`, 429, 'x', { 'retry-after': '5' }));
    await thrown(s.search('slow'));
    await thrown(s.later(2000, 'slow'));
    expect(s.urls()).toHaveLength(2);
  });
});

describe('error mapping', () => {
  it('maps the recorded 500 to network with no reason', async () => {
    const s = await session();
    const error = await thrown(s.search('server-error'));
    expect(error.code).toBe('network');
    expect(error.reason).toBeUndefined();
    expect(error.message).toContain('500');
  });

  it('maps a 502 and a 5xx with a JSON body to network', async () => {
    const s = await session(answer(`${API}&title=bad`, 502, { json: { error: 'x' } }));
    expect(await thrown(s.search('bad'))).toMatchObject({ code: 'network' });
  });

  it('maps an HTML page with status 200 to network, never plugin-fault', async () => {
    const s = await session();
    const error = await thrown(s.search('html-error-page'));
    expect(error.code).toBe('network');
    expect(error.reason).toBeUndefined();
  });

  it('keeps the catalogue not-found answer an empty result', async () => {
    const s = await session();
    expect(await s.search('zzz-no-such-recording')).toEqual({ items: [] });
  });

  it('lets a transport failure propagate as the host made it', async () => {
    const s = await session();
    expect(await thrown(s.search('uncached-offline'))).toMatchObject({ code: 'network', reason: 'offline' });
  });
});

describe('request spacing', () => {
  it('rejects a second call less than a second after a request, with a 1 second hint and no request', async () => {
    const s = await session();
    await s.search('dracula');
    expect(await thrown(s.later(999, 'frankenstein'))).toMatchObject({ code: 'rate-limited', retryAfterSeconds: 1 });
    expect(s.urls()).toHaveLength(1);
  });

  it('accepts a call exactly 1 second after the last request', async () => {
    const s = await session();
    await s.search('dracula');
    await s.later(1000, 'zzz-no-such-recording');
    expect(s.urls()).toHaveLength(2);
  });

  it('measures from the last request, so a rejected call does not extend the wait', async () => {
    const s = await session();
    await s.search('dracula');
    await thrown(s.later(600, 'frankenstein'));
    await s.later(400, 'zzz-no-such-recording');
    expect(s.urls()).toHaveLength(2);
  });

  it('does not space the requests inside one call', async () => {
    const s = await session();
    await s.search('Bram Stoker'); // title, then author, at one instant
    expect(s.urls()).toHaveLength(2);
  });

  it('answers from the cache without a request even inside the spacing window', async () => {
    const s = await session();
    const first = await s.search('dracula');
    expect(await s.later(10, 'dracula')).toEqual(first);
    expect(s.urls()).toHaveLength(1);
  });

  it('ignores a last-request time in the future (the device clock went back)', async () => {
    const s = await session();
    await s.search('dracula');
    s.clock.set(Date.UTC(2025, 0, 1));
    await s.search('zzz-no-such-recording');
    expect(s.urls()).toHaveLength(2);
  });
});

describe('the per-call request cap', () => {
  it('sends at most 3 requests for any search', async () => {
    const s = await session();
    for (const query of ['dracula', 'Bram Stoker', 'zzz-no-such-recording', 'Some Name']) {
      const before = s.urls().length;
      await s.later(1000, query).catch(() => undefined);
      expect(s.urls().length - before).toBeLessThanOrEqual(3);
    }
  });
});

describe('the 10 minute cache', () => {
  it('serves a repeat 5 minutes later without a request', async () => {
    const s = await session();
    const first = await s.search('cached-search');
    expect(await s.later(5 * MINUTE, 'cached-search')).toEqual(first);
    expect(s.urls()).toHaveLength(1);
  });

  it('returns the cached results when the device is offline', async () => {
    // The fixture answers once, then the transport fails offline for the same request.
    const s = await session();
    const first = await s.search('cached-search');
    expect(first.items.length).toBeGreaterThan(0);
    expect(await s.later(5 * MINUTE, 'cached-search')).toEqual(first);
  });

  it('asks again once the entry is 10 minutes old, and then reports offline', async () => {
    const s = await session();
    await s.search('cached-search');
    expect(await thrown(s.later(10 * MINUTE, 'cached-search'))).toMatchObject({ code: 'network', reason: 'offline' });
    expect(s.urls()).toHaveLength(2);
  });

  it('rejects with network reason offline when nothing is cached', async () => {
    const s = await session();
    expect(await thrown(s.search('uncached-offline'))).toMatchObject({ code: 'network', reason: 'offline' });
  });

  it('keys the cache by request URL', async () => {
    const s = await session();
    await s.search('dracula');
    await s.later(1000, 'zzz-no-such-recording');
    expect(s.urls()).toHaveLength(2);
  });

  it('does not cache an answer that is not a catalogue page', async () => {
    const s = await session();
    await thrown(s.search('html-error-page'));
    await thrown(s.later(1000, 'html-error-page'));
    expect(s.urls()).toHaveLength(2);
  });

  it('does not serve an entry from the future (the device clock went back)', async () => {
    const s = await session();
    await s.search('dracula');
    s.clock.set(Date.UTC(2025, 0, 1));
    await s.search('dracula');
    expect(s.urls()).toHaveLength(2);
  });

  it('stays within the storage quota, evicting the oldest entries', async () => {
    const fixtures = Array.from({ length: 70 }, (_, i) =>
      answer(`${API}&title=q${i}`, 200, { json: { books: books(20, i * 20 + 1).map((b) => ({ ...b, description: 'd'.repeat(9000) })) } }),
    ).flat();
    const s = await session(fixtures);
    for (let i = 0; i < 70; i += 1) await s.later(1000, `q${i}`);
    const keys = (await s.host.storage.keys()) as string[];
    expect(keys.filter((k) => k.startsWith('lv1.c.')).length).toBeLessThanOrEqual(40);
    let bytes = 0;
    for (const k of keys) bytes += JSON.stringify(await s.host.storage.get(k)).length;
    expect(bytes).toBeLessThan(1024 * 1024);
    const before = s.urls().length;
    await s.later(1000, 'q69'); // the newest is still cached
    expect(s.urls()).toHaveLength(before);
    await s.later(1000, 'q0'); // the oldest was evicted
    expect(s.urls()).toHaveLength(before + 1);
  });
});
