// search of the mock store plugin (REF-507), run in the SDK's MockHost with the recorded fixtures: no network.
// Synthetic inline fixtures (not in the recorded files): paged catalogue and library, 429 with Retry-After, 503, a bad
// page token (400), an answer that is not a catalogue.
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
  const engine = await host.load(bundle, { entryPoints: ['search'] });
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

type Page = { items: { id: string; availability: unknown; coverUrl?: string }[]; nextPage?: string };
const SIGNED_IN = { access: 'access-mixed', refresh: 'refresh-mixed' };
const hasPrice = (v: unknown) => /price|usd|gbp|eur|\$|£|€/i.test(JSON.stringify(v));

describe('search', () => {
  it('tags a title MP3 when the store says so, and gives no tag for a format it does not state or we do not know', async () => {
    const items = [
      { ...title('stated', true), audioMimeType: 'audio/mpeg' },
      title('silent', true),
      { ...title('other', true), audioMimeType: 'audio/x-unknown' },
    ];
    const t = await start({ fixtures: inline([{ url: '/v1/titles?marketplace=us', status: 200, body: { items } }]) });
    const page = (await t.engine.call('search', [{ text: '' }, null])) as { items: { id: string; tags?: string[] }[] };
    expect(page.items.map((i) => [i.id, i.tags])).toEqual([['stated', ['MP3']], ['silent', undefined], ['other', undefined]]);
    const r = await start();
    const recordedPage = (await r.engine.call('search', [{ text: '' }, null])) as { items: { tags?: string[] }[] };
    expect(recordedPage.items.every((i) => i.tags?.join() === 'MP3')).toBe(true);
  });

  it('signed out: a plain request, credit availability for credit-eligible titles, the others omitted, no price', async () => {
    const t = await start();
    const page = (await t.engine.call('search', [{ text: '' }, null])) as Page;
    expect(page.items.length).toBeGreaterThan(0);
    expect(page.items.every((i) => JSON.stringify(i.availability) === '{"credits":1}')).toBe(true);
    expect(page.items.map((i) => i.id)).not.toContain('a-christmas-carol');
    expect(hasPrice(page)).toBe(false);
    expect(page.items[0]!.coverUrl).toMatch(/^https:\/\/mock-store\.golpo\.test\/v1\/titles\/.+\/cover$/);
    const requests = t.host.fetch!.requests;
    expect(requests.map((r) => r.url)).toEqual([STORE + '/v1/titles?marketplace=us']);
    expect(JSON.stringify(requests[0])).not.toMatch(/authorization/i);
  });

  it('signed in: the owned title is owned, the others show a credit, the not eligible one is omitted', async () => {
    const t = await start({ tokens: SIGNED_IN });
    const page = (await t.engine.call('search', [{ text: '' }, null])) as Page;
    const byId = new Map(page.items.map((i) => [i.id, i.availability]));
    expect(byId.get('dracula')).toBe('owned');
    expect(byId.get('moby-dick')).toEqual({ credits: 1 });
    expect(byId.has('a-christmas-carol')).toBe(false);
    expect(hasPrice(page)).toBe(false);
  });

  it('sends the query words and the marketplace setting', async () => {
    const t = await start({ settings: { marketplace: 'uk' } });
    const page = (await t.engine.call('search', [{ text: '' }, null])) as Page;
    expect(t.host.fetch!.requests[0]!.url).toBe(STORE + '/v1/titles?marketplace=uk');
    expect(page.items.map((i) => i.id)).toContain('through-the-looking-glass');
    expect(page.items.map((i) => i.id)).not.toContain('moby-dick');
    const d = await start({ settings: { marketplace: 'us' } });
    expect(((await d.engine.call('search', [{ text: 'dracula' }, null])) as Page).items.map((i) => i.id)).toEqual(['dracula']);
    expect(d.host.fetch!.requests[0]!.url).toBe(STORE + '/v1/titles?marketplace=us&q=dracula');
  });

  it('answers an empty result with no next page', async () => {
    const t = await start();
    expect(await t.engine.call('search', [{ text: 'zzz-no-such-title' }, null])).toEqual({ items: [] });
  });

  it('passes the store page token through as nextPage and back as pageToken', async () => {
    const fixtures = inline([
      { url: '/v1/titles?marketplace=us', status: 200, body: { items: [title('one', true)], nextPage: 'tok-2' } },
      { url: '/v1/titles?marketplace=us&pageToken=tok-2', status: 200, body: { items: [title('two', true)] } },
    ]);
    const t = await start({ fixtures });
    const first = (await t.engine.call('search', [{ text: '' }, null])) as Page;
    expect(first.nextPage).toBe('tok-2');
    const second = (await t.engine.call('search', [{ text: '' }, first.nextPage!])) as Page;
    expect(second.items.map((i) => i.id)).toEqual(['two']);
    expect('nextPage' in second).toBe(false);
  });

  it('follows the library pages to find every owned title', async () => {
    const bearer = 'access-x';
    const fixtures = inline([
      { url: '/v1/titles?marketplace=us', status: 200, body: { items: [title('one', false), title('two', false)] } },
      { url: '/v1/library', status: 200, bearer, body: { items: [{ titleId: 'one' }], nextPage: 'lib-2' } },
      { url: '/v1/library?pageToken=lib-2', status: 200, bearer, body: { items: [{ titleId: 'two' }] } },
    ]);
    const t = await start({ tokens: { access: bearer, refresh: 'refresh-x' }, fixtures });
    const page = (await t.engine.call('search', [{ text: '' }, null])) as Page;
    expect(page.items.map((i) => [i.id, i.availability])).toEqual([['one', 'owned'], ['two', 'owned']]);
  });

  const catalogue = (a: Omit<Answer, 'url'>) => inline([{ url: '/v1/titles?marketplace=us', ...a }]);

  it('maps 429 to rate-limited honouring Retry-After', async () => {
    const t = await start({ fixtures: catalogue({ status: 429, headers: { 'retry-after': '30' }, body: { error: 'rate-limited' } }) });
    const f = await fault(t.engine.call('search', [{ text: '' }, null]));
    expect(f.code).toBe('rate-limited');
    expect(f.retryAfterSeconds).toBe(30);
  });

  it('maps 503 to network with no reason', async () => {
    const t = await start({ fixtures: catalogue({ status: 503, body: { error: 'unavailable' } }) });
    const f = await fault(t.engine.call('search', [{ text: '' }, null]));
    expect([f.code, f.reason]).toEqual(['network', undefined]);
    expect(f.message).toContain('503');
  });

  it('maps an answer that is not a catalogue to network with no reason', async () => {
    const t = await start({ fixtures: catalogue({ status: 200, body: { hello: 'world' } }) });
    const f = await fault(t.engine.call('search', [{ text: '' }, null]));
    expect([f.code, f.reason]).toEqual(['network', undefined]);
  });

  it('maps a page token the store rejects to network with no reason, the detail in the message', async () => {
    const fixtures = inline([{ url: '/v1/titles?marketplace=us&pageToken=bad', status: 400, body: { error: 'invalid-page-token' } }]);
    const t = await start({ fixtures });
    const f = await fault(t.engine.call('search', [{ text: '' }, 'bad']));
    expect([f.code, f.reason]).toEqual(['network', undefined]);
    expect(f.message).toContain('400');
  });
});
