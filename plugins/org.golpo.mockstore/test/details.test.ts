// getDetails of the mock store plugin (REF-508), run in the SDK's MockHost with the recorded fixtures: no network.
// Recorded fixtures: details.json, account.json, library.json (sessions credit-offered, no-credits, already-owned).
// Synthetic inline fixtures (not in the recorded files): a series, a title that is neither owned nor credit-eligible,
// an unknown title (404), 429, 503, an answer that is not details.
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

interface Answer {
  url: string;
  status: number;
  headers?: Record<string, string>;
  body: unknown;
  bearer?: string;
}
const inline = (answers: Answer[]): Fixture[] =>
  parseFixtureFile(
    JSON.stringify({
      format: 1,
      fixtures: answers.map((a) => ({
        request: { method: 'GET', url: STORE + a.url, ...(a.bearer === undefined ? {} : { headers: { authorization: 'Bearer ' + a.bearer } }) },
        response: { status: a.status, headers: { 'content-type': 'application/json', ...(a.headers ?? {}) }, body: { json: a.body } },
      })),
    }),
    'inline',
  );

const title = (id: string, creditEligible: boolean) => ({ id, title: id, authors: ['A'], narrators: ['N'], durationSeconds: 5, creditEligible, coverPath: `/v1/titles/${id}/cover` });

async function start(opts: { tokens?: { access: string; refresh: string }; settings?: Record<string, string>; fixtures?: Fixture[] } = {}) {
  const clock = new MockClock();
  const host = new MockHost({ manifest: MANIFEST, clock, fixtures: opts.fixtures ?? recorded() });
  if (opts.tokens !== undefined) {
    host.secureStorage!.seed({
      [STORAGE_KEYS.accessToken]: opts.tokens.access,
      [STORAGE_KEYS.refreshToken]: opts.tokens.refresh,
      [STORAGE_KEYS.accessExpiresAt]: String(clock.now() + 600_000),
    });
  }
  if (opts.settings !== undefined) host.settings!.setValues(opts.settings);
  const engine = await host.load(bundle, { entryPoints: ['getDetails'] });
  open.push(engine);
  return { host, engine };
}

async function fault(promise: Promise<unknown>) {
  const error = await promise.then(
    () => undefined,
    (e: unknown) => e,
  );
  expect(error).toBeInstanceOf(PluginFault);
  const t = (error as PluginFault).thrown as { code?: string; reason?: string; message?: string; retryAfterSeconds?: number } | undefined;
  return { ...(t ?? {}), message: t?.message ?? (error as PluginFault).detail };
}

type Details = {
  id: string;
  availability: unknown;
  acquireMethods?: string[];
  chapters?: { title: string; durationSeconds?: number }[];
  sampleUrl?: string;
  sizeBytes?: number;
  series?: unknown;
  description?: string;
};
// No object key anywhere names a price (the free-text description may use any word).
const hasPrice = (v: unknown): boolean =>
  Array.isArray(v) ? v.some(hasPrice) : v !== null && typeof v === 'object' && Object.entries(v).some(([k, x]) => /price|cost|amount|currency|money/i.test(k) || hasPrice(x));
const DRACULA_SIZES = { standard: 239404, high: 479738 };

const detail = (id: string, extra: Record<string, unknown> = {}) => ({
  id,
  title: id,
  authors: ['A'],
  creditEligible: true,
  samplePath: `/v1/titles/${id}/sample`,
  qualities: { standard: { sizeBytes: 10 }, high: { sizeBytes: 20 } },
  chapters: [{ title: 'One', durationSeconds: 5 }],
  ...extra,
});

describe('getDetails', () => {
  it('signed out: public request only, a credit-eligible title shows a credit but offers no method, sample and size set', async () => {
    const t = await start();
    const d = (await t.engine.call('getDetails', ['moby-dick'])) as Details;
    expect(d.id).toBe('moby-dick');
    expect(d.availability).toEqual({ credits: 1 });
    expect(d.acquireMethods).toEqual([]);
    expect(d.sampleUrl).toBe(STORE + '/v1/titles/moby-dick/sample');
    expect(d.sizeBytes).toBe(544505);
    expect(d.chapters!.length).toBeGreaterThan(0);
    expect(typeof d.description).toBe('string');
    expect('series' in d).toBe(false);
    expect(hasPrice(d)).toBe(false);
    expect(t.host.fetch!.requests.map((r) => r.url)).toEqual([STORE + '/v1/titles/moby-dick?marketplace=us']);
  });

  it('offers credit to a signed-in user with credits who does not own a credit-eligible title', async () => {
    const t = await start({ tokens: { access: 'access-credit-offered', refresh: 'refresh-credit-offered' } });
    const d = (await t.engine.call('getDetails', ['moby-dick'])) as Details;
    expect(d.acquireMethods).toEqual(['credit']);
    expect(d.availability).toEqual({ credits: 1 });
    expect(hasPrice(d)).toBe(false);
  });

  it('offers nothing when the account has 0 credits', async () => {
    const t = await start({ tokens: { access: 'access-no-credits', refresh: 'refresh-no-credits' } });
    const d = (await t.engine.call('getDetails', ['moby-dick'])) as Details;
    expect(d.acquireMethods).toEqual([]);
    expect(hasPrice(d)).toBe(false);
  });

  it('offers nothing for an owned title and reports owned', async () => {
    const t = await start({ tokens: { access: 'access-already-owned', refresh: 'refresh-already-owned' } });
    const d = (await t.engine.call('getDetails', ['dracula'])) as Details;
    expect(d.acquireMethods).toEqual([]);
    expect(d.availability).toBe('owned');
  });

  it('reports the total size of the selected quality, high by default', async () => {
    const high = await start();
    expect(((await high.engine.call('getDetails', ['dracula'])) as Details).sizeBytes).toBe(DRACULA_SIZES.high);
    const standard = await start({ settings: { quality: 'standard' } });
    expect(((await standard.engine.call('getDetails', ['dracula'])) as Details).sizeBytes).toBe(DRACULA_SIZES.standard);
  });

  it('includes the series when the store has one', async () => {
    const t = await start({ fixtures: inline([{ url: '/v1/titles/s1?marketplace=us', status: 200, body: detail('s1', { series: { name: 'The Cycle', position: 2 } }) }]) });
    expect(((await t.engine.call('getDetails', ['s1'])) as Details).series).toEqual({ name: 'The Cycle', position: 2 });
  });

  it('sums the chapters when the store gives no total, and omits the size when a chapter has none', async () => {
    const chapters = [
      { title: 'a', durationSeconds: 1, audio: { high: { sizeBytes: 3 } } },
      { title: 'b', durationSeconds: 1, audio: { high: { sizeBytes: 4 } } },
    ];
    const sum = await start({ fixtures: inline([{ url: '/v1/titles/s2?marketplace=us', status: 200, body: detail('s2', { qualities: {}, chapters }) }]) });
    expect(((await sum.engine.call('getDetails', ['s2'])) as Details).sizeBytes).toBe(7);
    const none = await start({ fixtures: inline([{ url: '/v1/titles/s3?marketplace=us', status: 200, body: detail('s3', { qualities: {}, chapters: [chapters[0], { title: 'b' }] }) }]) });
    expect('sizeBytes' in ((await none.engine.call('getDetails', ['s3'])) as Details)).toBe(false);
  });

  it('rejects an unknown title with not-entitled reason not-found', async () => {
    const t = await start({ fixtures: inline([{ url: '/v1/titles/nope?marketplace=us', status: 404, body: { error: 'title-not-found' } }]) });
    const f = await fault(t.engine.call('getDetails', ['nope']));
    expect([f.code, f.reason]).toEqual(['not-entitled', 'not-found']);
  });

  it('rejects a title that is neither owned nor credit-eligible, as search omits it', async () => {
    const t = await start({ fixtures: inline([{ url: '/v1/titles/c1?marketplace=us', status: 200, body: detail('c1', { creditEligible: false }) }]) });
    const f = await fault(t.engine.call('getDetails', ['c1']));
    expect([f.code, f.reason]).toEqual(['not-entitled', 'not-found']);
  });

  it('maps 429 to rate-limited, 503 to network and an unusable answer to network, with no reason', async () => {
    const limited = await start({ fixtures: inline([{ url: '/v1/titles/x?marketplace=us', status: 429, headers: { 'retry-after': '7' }, body: {} }]) });
    const l = await fault(limited.engine.call('getDetails', ['x']));
    expect([l.code, l.retryAfterSeconds]).toEqual(['rate-limited', 7]);
    const down = await start({ fixtures: inline([{ url: '/v1/titles/x?marketplace=us', status: 503, body: {} }]) });
    const d = await fault(down.engine.call('getDetails', ['x']));
    expect([d.code, d.reason]).toEqual(['network', undefined]);
    const odd = await start({ fixtures: inline([{ url: '/v1/titles/x?marketplace=us', status: 200, body: { hello: 'world' } }]) });
    const o = await fault(odd.engine.call('getDetails', ['x']));
    expect([o.code, o.reason]).toEqual(['network', undefined]);
  });
});
