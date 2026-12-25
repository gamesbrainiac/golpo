// The marketplace and quality settings of the mock store plugin (REF-513), run in the SDK's MockHost: no network.
// The requests are read from the host's request record; an entry point may fail on an unanswered request, the request
// it sent is what these tests look at, so no store fixture is needed for the setting values the recording lacks.
import { readdirSync, readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeAll, describe, expect, it } from 'vitest';
import { bundlePlugin, type Fixture, type HarnessEngine, MockClock, MockHost, parseFixtureFile } from '@golpoaudio/plugin-sdk';
import { STORAGE_KEYS } from '../src/keys.js';

const DIR = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const MANIFEST = JSON.parse(readFileSync(join(DIR, 'manifest.json'), 'utf8'));
const STORE = 'https://mock-store.golpo.test';
const TOKEN = 'ConfirmationTokenAbc123';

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

const FIXTURES = join(DIR, 'fixtures');
const recorded = (): Fixture[] =>
  readdirSync(FIXTURES)
    .filter((f) => f.endsWith('.json'))
    .flatMap((f) => parseFixtureFile(readFileSync(join(FIXTURES, f), 'utf8'), f));
// The recorded licence of the 'download' session (high quality) with the store not knowing the title in the three
// marketplaces: the plugin then reports the files as the generic book, so the title request is sent after the licence.
const downloadFixtures = (): Fixture[] => [
  ...recorded().filter((f) => f.request.url.endsWith('/v1/titles/dracula/licence?quality=high') && JSON.stringify(f.request).includes('access-download')),
  ...['us', 'uk', 'de'].flatMap((m) =>
    parseFixtureFile(
      JSON.stringify({ format: 1, fixtures: [{ request: { method: 'GET', url: `${STORE}/v1/titles/dracula?marketplace=${m}` }, response: { status: 404, headers: { 'content-type': 'application/json' }, body: { json: {} } } }] }),
      'inline',
    ),
  ),
];

async function start(settings: Record<string, unknown> | undefined, session = 'x', fixtures: Fixture[] = []) {
  const clock = new MockClock();
  const host = new MockHost({ manifest: MANIFEST, clock, fixtures });
  host.secureStorage!.seed({
    [STORAGE_KEYS.accessToken]: 'access-' + session,
    [STORAGE_KEYS.refreshToken]: 'refresh-' + session,
    [STORAGE_KEYS.accessExpiresAt]: String(clock.now() + 600_000),
  });
  if (settings !== undefined) host.settings!.setValues(settings as Record<string, string>);
  const engine = await host.load(bundle, { entryPoints: ['search', 'getDetails', 'getDownload', 'acquire'] });
  open.push(engine);
  // Every request sent so far, as "METHOD url" (with the body of a purchase).
  const sent = () => host.fetch!.requests.map((r) => `${r.method} ${r.url.slice(STORE.length)}${r.method === 'POST' ? ' ' + String(r.body ?? '') : ''}`);
  const run = async (member: string, args: unknown[]) => {
    await engine.call(member, args).catch(() => undefined);
  };
  return { host, engine, sent, run };
}

const MARKET_OF = {
  search: 'GET /v1/titles?marketplace=',
  getDetails: 'GET /v1/titles/dracula?marketplace=',
  getDownload: 'GET /v1/titles/dracula?marketplace=',
} as const;

describe('marketplace is carried by every request that depends on it', () => {
  const entries: [string, unknown[]][] = [
    ['search', [{ text: '' }, null]],
    ['getDetails', ['dracula']],
    ['getDownload', ['dracula']],
  ];
  for (const market of ['us', 'uk', 'de']) {
    for (const [name, args] of entries) {
      it(`${name} asks for marketplace ${market}`, async () => {
        const t = name === 'getDownload' ? await start({ marketplace: market }, 'download', downloadFixtures()) : await start({ marketplace: market });
        await t.run(name, args);
        expect(t.sent()).toContain(MARKET_OF[name as keyof typeof MARKET_OF] + market);
      });
    }
    it(`acquire names marketplace ${market} in the purchase body only when it is not the store's default`, async () => {
      const answer = (method: string, path: string, status: number, extra: Record<string, unknown> = {}) => ({
        request: { method, url: STORE + path, headers: { authorization: 'Bearer access-x', ...(method === 'POST' ? { 'idempotency-key': TOKEN } : {}) }, ...extra },
        response: { status, headers: { 'content-type': 'application/json' }, body: { json: {} } },
      });
      const body = market === 'us' ? { titleId: 'dracula', method: 'credit' } : { titleId: 'dracula', method: 'credit', marketplace: market };
      const fixtures = parseFixtureFile(
        JSON.stringify({ format: 1, fixtures: [answer('GET', '/v1/library/dracula', 403), answer('POST', '/v1/purchases', 201, { body: { json: body } })] }),
        'inline',
      );
      const t = await start({ marketplace: market }, 'x', fixtures);
      expect(await t.engine.call('acquire', ['dracula', 'credit', { confirmationToken: TOKEN }])).toEqual({ status: 'owned' });
      expect(t.sent()).toHaveLength(2);
    });
  }
});

describe('quality is carried by the licence request', () => {
  for (const q of ['standard', 'high']) {
    it(`getDownload asks for the ${q} licence`, async () => {
      const t = await start({ quality: q });
      await t.run('getDownload', ['dracula']);
      expect(t.sent()).toContain(`GET /v1/titles/dracula/licence?quality=${q}`);
    });
  }
  it('no request other than the licence carries the quality, and none but the title requests and the purchase carry the marketplace', async () => {
    const t = await start({ marketplace: 'de', quality: 'standard' });
    for (const [name, args] of [['search', [{ text: '' }, null]], ['getDetails', ['dracula']], ['getDownload', ['dracula']]] as [string, unknown[]][]) await t.run(name, args);
    for (const r of t.sent()) {
      if (r.includes('quality=')) expect(r).toMatch(/\/licence\?quality=standard$/);
      if (r.includes('marketplace=')) expect(r).toMatch(/^GET \/v1\/titles(\/dracula)?\?marketplace=de/);
    }
  });
});

describe('defaults', () => {
  const declared = (key: string) => MANIFEST.settings.find((s: { key: string }) => s.key === key);
  const optionValues = (key: string) => declared(key).options.map((o: { value: string }) => o.value);

  it('with nothing stored the manifest defaults apply to the requests', async () => {
    const t = await start(undefined);
    await t.run('search', [{ text: '' }, null]);
    await t.run('getDownload', ['dracula']);
    expect(t.sent()).toContain(`GET /v1/titles?marketplace=${declared('marketplace').default}`);
    expect(t.sent()).toContain(`GET /v1/titles/dracula/licence?quality=${declared('quality').default}`);
  });

  it('the declared defaults are us and high and are among the declared options', () => {
    expect(declared('marketplace').default).toBe('us');
    expect(declared('quality').default).toBe('high');
    for (const key of ['marketplace', 'quality']) expect(optionValues(key)).toContain(declared(key).default);
  });

  for (const bad of ['fr', '', 'HIGH', 'ultra', 5, null, ['uk']]) {
    it(`a stored value outside the options (${JSON.stringify(bad)}) falls back to the default and is never sent`, async () => {
      const t = await start({ marketplace: bad, quality: bad });
      await t.run('search', [{ text: '' }, null]);
      await t.run('getDownload', ['dracula']);
      const sent = t.sent();
      expect(sent).toContain(`GET /v1/titles?marketplace=${declared('marketplace').default}`);
      expect(sent).toContain(`GET /v1/titles/dracula/licence?quality=${declared('quality').default}`);
      expect(sent.join('\n')).not.toMatch(/marketplace=(?!us\b)|quality=(?!high\b)/);
    });
  }
});

describe('settings are read live', () => {
  it('a changed setting takes effect on the next call of the same engine', async () => {
    const t = await start({ marketplace: 'us', quality: 'high' });
    await t.run('search', [{ text: '' }, null]);
    t.host.settings!.setValues({ marketplace: 'de', quality: 'standard' });
    await t.run('search', [{ text: '' }, null]);
    await t.run('getDownload', ['dracula']);
    expect(t.sent().filter((r) => r.startsWith('GET /v1/titles?'))).toEqual(['GET /v1/titles?marketplace=us', 'GET /v1/titles?marketplace=de']);
    expect(t.sent()).toContain('GET /v1/titles/dracula/licence?quality=standard');
    t.host.settings!.setValues({ quality: 'high' });
    await t.run('getDownload', ['dracula']);
    expect(t.sent()).toContain('GET /v1/titles/dracula/licence?quality=high');
  });
});

describe('what the manifest does not declare', () => {
  const keys: string[] = MANIFEST.settings.map((s: { key: string }) => s.key);
  const text = JSON.stringify(MANIFEST.settings.map((s: { key: string; label: string; options?: { value: string; label: string }[] }) => [s.key, s.label, s.options ?? []]));

  it('declares exactly marketplace and quality', () => {
    expect([...keys].sort()).toEqual(['marketplace', 'quality']);
  });
  it('declares no setting that could skip, pre-approve or soften the spend confirmation', () => {
    expect(text).not.toMatch(/confirm|approv|spend|purchase|credit|prompt|ask|auto|skip|always|remember|one-?tap|buy/i);
  });
  it('declares no Wi-Fi-only or network-type setting (the host owns the per-plugin network setting)', () => {
    expect(text).not.toMatch(/wi-?fi|wireless|metered|cellular|mobile|data|network|download over|only on/i);
  });
  it('states in the README that confirmation and Wi-Fi are host concerns', () => {
    const readme = readFileSync(join(DIR, 'README.md'), 'utf8');
    expect(readme).toMatch(/spend confirmation[^.]*host/i);
    expect(readme).toMatch(/Wi-Fi[^.]*host/i);
  });
});
