// The `preparing` detail of a still-preparing getDownload answer (DBR-703, add-librivox-debrid 7.3, design D15): for each
// provider and each state of D15's table, the exact detail the plugin's real entry (src/index.ts, API 1.2) throws, on the
// scrubbed fixtures of fixtures/debrid. Where no recorded answer has a state, the answer is a recorded one with the
// named fields changed (`edit`), written here from the shape the clients already parse; those cases are marked HAND-BUILT
// below. No network, only the placeholder key TEST-KEY.
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeAll, describe, expect, it } from 'vitest';
import { bundlePlugin, type Fixture, HarnessEngine, MockClock, MockHost, parseFixtureFile, PluginFault } from '@golpoaudio/plugin-sdk';
import { PROVIDER_LABEL, type ProviderId } from '../src/debrid/provider.js';

const DIR = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const MANIFEST = JSON.parse(readFileSync(join(DIR, 'manifest.json'), 'utf8')) as {
  apiVersion: string;
  permissions: { network: string[] };
  settings: { key: string; options?: { value: string; label: string }[] }[];
};
const KEY = 'TEST-KEY';
const RECORDING = '9001';
const ITEM = 'beacon_test_librivox';
const INFO = 'd6:lengthi5e4:name1:x12:piece lengthi16e6:pieces20:AAAAAAAAAAAAAAAAAAAAe';
const HASH = createHash('sha1').update(INFO).digest('hex');
const TORRENT = Buffer.from(`d8:announce3:foo4:info${INFO}e`);
const FILES = [1, 2, 3].map((n) => ({ name: `${ITEM}_0${n}_64kb.mp3`, size: n * 1048576 }));

type Json = Record<string, any>;
interface Doc {
  fixtures: Array<{ request: Json; response: Json }>;
}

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

/** A recorded debrid fixture file, edited by `edit`. */
function recorded(file: string, edit: (d: Doc) => void = () => {}): Fixture[] {
  const doc = JSON.parse(readFileSync(join(DIR, 'fixtures/debrid', `${file}.json`), 'utf8')) as Doc;
  edit(doc);
  return parseFixtureFile(JSON.stringify(doc), file);
}
const entryOf = (d: Doc) => d.fixtures[0] as { request: Json; response: Json };
const torboxData = (d: Doc): Json => entryOf(d).response['body'].json.data;
const premiumizeTransfer = (d: Doc): Json => entryOf(d).response['body'].json.transfers[0];

/** The catalogue record and archive metadata of the test item (the direct route's side). */
function archive(): Fixture[] {
  const sections = FILES.map((f, i) => ({ section_number: String(i + 1), title: `Lesson ${i + 1}`, listen_url: `https://archive.org/download/${ITEM}/${f.name}`, playtime: '60' }));
  const json = (url: string, body: unknown) => ({ request: { method: 'GET', url }, response: { status: 200, headers: { 'content-type': 'application/json' }, body: { json: body } } });
  return parseFixtureFile(
    JSON.stringify({
      format: 1,
      fixtures: [
        json(`https://librivox.org/api/feed/audiobooks?format=json&extended=1&id=${RECORDING}`, { books: [{ id: RECORDING, title: 'Beacon (fixture)', url_iarchive: `https://archive.org/details/${ITEM}`, sections }] }),
        json(`https://archive.org/metadata/${ITEM}`, { metadata: { identifier: ITEM }, files: FILES.map((f) => ({ name: f.name, size: String(f.size), format: '64Kbps MP3' })) }),
        { request: { method: 'GET', url: `https://archive.org/download/${ITEM}/${ITEM}_archive.torrent` }, response: { status: 200, body: { base64: TORRENT.toString('base64') } } },
      ],
    }),
    'archive',
  );
}

interface Thrown {
  fault: PluginFault;
  host: MockHost;
  /** Everything an error shows: message, detail, thrown record, String() and stack. */
  everything: string;
}

/** One getDownload on the real entry with the provider's transfer stored under `storedId`, which must be answered by `answers`. */
async function preparingCall(provider: ProviderId, storedId: string, answers: Fixture[]): Promise<Thrown> {
  const settings = { downloadRoute: provider, [provider === 'torbox' ? 'torboxApiKey' : 'premiumizeApiKey']: KEY };
  const host = new MockHost({ manifest: MANIFEST, fixtures: [...archive(), ...answers], settings });
  await host.storage.set(`debrid.${provider}.${ITEM}`, { id: storedId, at: Date.now() });
  const engine = await HarnessEngine.load(bundle, { entryPoints: ['search', 'getDetails', 'getDownload'], ...host.engineOptions() });
  open.push(engine);
  try {
    await engine.call('getDownload', [RECORDING]);
  } catch (e) {
    if (!(e instanceof PluginFault)) throw e;
    host.assertNoUnmatched();
    return { fault: e, host, everything: [e.message, e.detail, JSON.stringify(e.thrown ?? null), String(e), e.stack ?? ''].join('\n') };
  }
  throw new Error('getDownload did not reject');
}

// Provider answers whose every value is unlike anything the plugin may pass on, to prove none of them reaches the error.
const TB_ETA = 7351;
const TB_SPEED = 98765;
const torbox = (id: number, change: { state: string; finished?: boolean; progress: number }) => (d: Doc) => {
  const e = entryOf(d);
  e.request['url'] = `https://api.torbox.app/v1/api/torrents/myitem?id=${id}&bypass_cache=true`;
  Object.assign(torboxData(d), {
    id,
    download_state: change.state,
    download_finished: change.finished ?? false,
    progress: change.progress,
    eta: TB_ETA,
    download_speed: TB_SPEED,
  });
};
const PM_MESSAGE_TEXT = 'peer-swarm-note-4417';
const premiumize = (change: { status: string; progress: number | null; message: string | null }) => (d: Doc) => {
  Object.assign(premiumizeTransfer(d), change);
};

interface Case {
  /** What the case is, and where its answer comes from. */
  name: string;
  provider: ProviderId;
  /** The recorded file, with the edit that makes the state (none: the file as recorded). */
  file: string;
  edit?: (d: Doc) => void;
  id: string;
  /** HAND-BUILT: the answer is a recorded one with fields changed, not a recorded answer of that state. */
  handBuilt: boolean;
  expected: { provider: string; stage?: string; progress?: number };
  percentInMessage?: string;
}

const TB = 'torbox' as const;
const PM = 'premiumize' as const;
const CASES: Case[] = [
  // ---- TorBox
  { name: 'downloading at 0.4 (recorded)', provider: TB, file: 'torbox-status-running', id: '4201', handBuilt: false, expected: { provider: 'TorBox', stage: 'fetching', progress: 0.4 }, percentInMessage: '40%' },
  { name: 'downloading at 0 keeps the fraction 0', provider: TB, file: 'torbox-status-running', edit: torbox(4201, { state: 'downloading', progress: 0 }), id: '4201', handBuilt: true, expected: { provider: 'TorBox', stage: 'fetching', progress: 0 } },
  { name: 'download_finished true, download_present false (recorded)', provider: TB, file: 'torbox-status-copying', id: '4202', handBuilt: false, expected: { provider: 'TorBox', stage: 'finalising' } },
  { name: 'uploading with finished true: no progress whatever the value', provider: TB, file: 'torbox-status-copying', edit: torbox(4202, { state: 'uploading', finished: true, progress: 0.37 }), id: '4202', handBuilt: true, expected: { provider: 'TorBox', stage: 'finalising' } },
  { name: 'stalled (no seeds) at 0 (written from the probe)', provider: TB, file: 'torbox-status-stalled', id: '4207', handBuilt: false, expected: { provider: 'TorBox', stage: 'queued' } },
  { name: 'queued at 0', provider: TB, file: 'torbox-status-stalled', edit: torbox(4207, { state: 'queued', progress: 0 }), id: '4207', handBuilt: true, expected: { provider: 'TorBox', stage: 'queued' } },
  { name: 'metaDL at 0', provider: TB, file: 'torbox-status-stalled', edit: torbox(4207, { state: 'metaDL', progress: 0 }), id: '4207', handBuilt: true, expected: { provider: 'TorBox', stage: 'queued' } },
  { name: 'checkingResumeData at 0', provider: TB, file: 'torbox-status-stalled', edit: torbox(4207, { state: 'checkingResumeData', progress: 0 }), id: '4207', handBuilt: true, expected: { provider: 'TorBox', stage: 'queued' } },
  { name: 'stalled (no seeds) at 0.936 (recorded on the tablet, 7.9): the figure stays', provider: TB, file: 'torbox-status-stalled-partial', id: '4208', handBuilt: false, expected: { provider: 'TorBox', stage: 'queued', progress: 0.936085 }, percentInMessage: '94%' },
  { name: 'queued with a fraction of 0.25: no figure (only a stopped fetch has one)', provider: TB, file: 'torbox-status-stalled', edit: torbox(4207, { state: 'queued', progress: 0.25 }), id: '4207', handBuilt: true, expected: { provider: 'TorBox', stage: 'queued' }, percentInMessage: '25%' },
  { name: 'stalled once finished is still copying', provider: TB, file: 'torbox-status-stalled', edit: torbox(4207, { state: 'stalled', finished: true, progress: 1 }), id: '4207', handBuilt: true, expected: { provider: 'TorBox', stage: 'finalising' } },
  { name: 'a state the table does not name has no stage', provider: TB, file: 'torbox-status-stalled', edit: torbox(4207, { state: 'paused', progress: 0.5 }), id: '4207', handBuilt: true, expected: { provider: 'TorBox' }, percentInMessage: '50%' },
  { name: 'a progress above 1 is not passed on', provider: TB, file: 'torbox-status-running', edit: torbox(4201, { state: 'downloading', progress: 1.5 }), id: '4201', handBuilt: true, expected: { provider: 'TorBox', stage: 'fetching' } },
  // ---- Premiumize
  { name: 'running at 0.4 with "from 0 peer" (recorded)', provider: PM, file: 'premiumize-status-running', id: 'TEST-TRANSFER-1', handBuilt: false, expected: { provider: 'Premiumize', stage: 'fetching', progress: 0.4 }, percentInMessage: '40%' },
  { name: 'running with no message: the figure is not shown, nothing says it is the files (7.6)', provider: PM, file: 'premiumize-status-running', edit: premiumize({ status: 'running', progress: 0.1, message: null }), id: 'TEST-TRANSFER-1', handBuilt: true, expected: { provider: 'Premiumize', stage: 'fetching' } },
  { name: 'running with "File 2 of 3 uploaded" (recorded)', provider: PM, file: 'premiumize-status-copying', id: 'TEST-TRANSFER-1', handBuilt: false, expected: { provider: 'Premiumize', stage: 'finalising' } },
  { name: 'running with "File 12 of 12 uploaded" and progress 1', provider: PM, file: 'premiumize-status-copying', edit: premiumize({ status: 'running', progress: 1, message: 'File 12 of 12 uploaded' }), id: 'TEST-TRANSFER-1', handBuilt: true, expected: { provider: 'Premiumize', stage: 'finalising' } },
  { name: 'queued at 0 (written from the documented status)', provider: PM, file: 'premiumize-status-queued', id: 'TEST-TRANSFER-1', handBuilt: false, expected: { provider: 'Premiumize', stage: 'queued' } },
  { name: 'queued with a progress above 0: no figure (7.6)', provider: PM, file: 'premiumize-status-queued', edit: premiumize({ status: 'queued', progress: 0.05, message: 'in queue' }), id: 'TEST-TRANSFER-1', handBuilt: true, expected: { provider: 'Premiumize', stage: 'queued' }, percentInMessage: '5%' },
  { name: 'queued with no progress at all', provider: PM, file: 'premiumize-status-queued', edit: premiumize({ status: 'queued', progress: null, message: null }), id: 'TEST-TRANSFER-1', handBuilt: true, expected: { provider: 'Premiumize', stage: 'queued' } },
  { name: 'a status the table does not name has no stage', provider: PM, file: 'premiumize-status-running', edit: premiumize({ status: 'waiting', progress: 0.2, message: null }), id: 'TEST-TRANSFER-1', handBuilt: true, expected: { provider: 'Premiumize' }, percentInMessage: '20%' },
  { name: 'a progress below 0 is not passed on', provider: PM, file: 'premiumize-status-running', edit: premiumize({ status: 'running', progress: -0.2, message: null }), id: 'TEST-TRANSFER-1', handBuilt: true, expected: { provider: 'Premiumize', stage: 'fetching' } },
];

describe('the preparing detail, state by state (design D15)', () => {
  it.each(CASES.map((c) => [`${c.provider}: ${c.name}${c.handBuilt ? ' [hand-built answer]' : ''}`, c] as const))('%s', async (_name, c) => {
    const t = await preparingCall(c.provider, c.id, recorded(c.file, c.edit));
    expect(t.fault.thrown?.code).toBe('rate-limited');
    expect(t.fault.thrown?.retryAfterSeconds).toBe(30);
    // The exact detail: no other member, no undefined member.
    expect(t.fault.thrown?.preparing).toEqual(c.expected);
    expect(Object.keys(t.fault.thrown?.preparing ?? {}).sort()).toEqual(Object.keys(c.expected).sort());
    if (c.percentInMessage !== undefined) expect(t.fault.message).toContain(c.percentInMessage);
    // The app keeps all of it: the label is a declared option label, the fraction is in range, the stage is known.
    const verdict = t.host.judgePreparing(t.fault.thrown?.preparing);
    expect(verdict.kept).toEqual(c.expected);
    expect(verdict.dropped).toEqual([]);
  });

  it('every case that builds its answer by hand is listed, and every state of the table has a case', () => {
    const states = (provider: ProviderId) => new Set(CASES.filter((c) => c.provider === provider).map((c) => `${c.expected.stage ?? 'none'}`));
    for (const provider of [TB, PM]) expect([...states(provider)].sort()).toEqual(['fetching', 'finalising', 'none', 'queued']);
    expect(CASES.filter((c) => !c.handBuilt).map((c) => c.file).sort()).toEqual([
      'premiumize-status-copying',
      'premiumize-status-queued',
      'premiumize-status-running',
      'torbox-status-copying',
      'torbox-status-running',
      'torbox-status-stalled',
      'torbox-status-stalled-partial',
    ]);
  });
});

// Task 7.6: on the owner's tablet a Premiumize transfer the provider did not hold showed 0%, 99%, 28%, 57%. The tablet's
// own recording of 2026-12-26 shows that the early 99% was the real end of the fetch ("from 0 peer, 69 MB of 69.1 MB"), and
// that what follows is a second step (task 7.7 below). The rule: a figure is passed on only while the message says the files
// come from peers; every other running answer has a stage and no figure. The messages of the 0.99 and 0.28 steps below are
// HAND-BUILT, the figures are the recorded sequence.
describe('a figure never drops (7.6)', () => {
  const step = (progress: number, message: string | null) => premiumize({ status: 'running', progress, message });
  const SEQUENCE: Array<[string, number, string | null, number | undefined]> = [
    ['0 from 0 peers', 0, 'from 0 peer', 0],
    ['0.99 while the message is not about peers', 0.99, 'Loading torrent metadata', undefined],
    ['0.99 with no message at all', 0.99, null, undefined],
    ['0.28 from peers', 0.28, 'Downloading from 4 peers', 0.28],
    ['0.57 from peers', 0.57, 'Downloading from 6 peers', 0.57],
  ];
  it('the recorded sequence 0, 0.99, 0.28, 0.57 shows no figure that later drops', async () => {
    const shown: Array<number | undefined> = [];
    for (const [, progress, message] of SEQUENCE) {
      const t = await preparingCall(PM, 'TEST-TRANSFER-1', recorded('premiumize-status-running', (d) => step(progress, message)(d)));
      expect(t.fault.thrown?.preparing?.stage).toBe('fetching');
      shown.push(t.fault.thrown?.preparing?.progress);
    }
    expect(shown).toEqual(SEQUENCE.map((s) => s[3]));
    const figures = shown.filter((v): v is number => v !== undefined);
    expect(figures).toEqual([...figures].sort((a, b) => a - b));
  });

  it.each([
    ['downloading', 'downloading'],
    ['metaDL', 'metaDL'],
  ])('TorBox %s: a figure only while downloading', async (_n, state) => {
    const t = await preparingCall(TB, '4201', recorded('torbox-status-running', torbox(4201, { state, progress: 0.99 })));
    expect(t.fault.thrown?.preparing?.progress).toBe(state === 'downloading' ? 0.99 : undefined);
  });
});

describe('the detail carries nothing else', () => {
  const wanted = new Set<string>(['provider', 'progress', 'stage']);
  const forbidden = (provider: ProviderId, c: Case): string[] => [
    KEY,
    HASH,
    ITEM,
    c.id,
    'https://',
    'magnet:',
    'api.torbox.app',
    'www.premiumize.me',
    String(TB_ETA),
    String(TB_SPEED),
    'eta',
    'speed',
    PM_MESSAGE_TEXT,
    'from 0 peer',
    'in queue',
    'File 2 of 3',
    ...(provider === 'torbox' ? ['peers', 'no seeds'] : []),
  ];

  it.each(CASES.map((c) => [`${c.provider}: ${c.name}`, c] as const))('%s', async (_name, c) => {
    const edit = (d: Doc) => {
      c.edit?.(d);
      // Add a provider message nobody may repeat, next to what the case already holds.
      if (c.provider === PM) premiumizeTransfer(d)['message'] = `${premiumizeTransfer(d)['message'] ?? 'x'} ${PM_MESSAGE_TEXT}`;
    };
    // The message of a Premiumize "File n of m uploaded" must still match its prefix: keep that case's own text first.
    const t = await preparingCall(c.provider, c.id, recorded(c.file, edit));
    expect(t.fault.thrown?.preparing).toEqual(c.expected);
    const detail = t.fault.thrown?.preparing ?? {};
    for (const member of Object.keys(detail)) expect(wanted.has(member), member).toBe(true);
    const text = JSON.stringify(detail);
    for (const word of forbidden(c.provider, c)) expect(text, word).not.toContain(word);
    // Nothing of the provider's answer is in the serialised error either, apart from the percent the message already had.
    for (const word of [KEY, HASH, 'https://', 'magnet:', String(TB_ETA), String(TB_SPEED), PM_MESSAGE_TEXT, 'from 0 peer', 'in queue', 'File 2 of 3', 'peers', 'no seeds', 'stalled', 'downloading', 'uploading']) {
      expect(t.everything, word).not.toContain(word);
    }
  });
});

describe('the label is the manifest option label', () => {
  const route = MANIFEST.settings.find((s) => s.key === 'downloadRoute');
  const labelOf = (value: string) => route?.options?.find((o) => o.value === value)?.label;

  it('names each provider as its downloadRoute option does', () => {
    expect(PROVIDER_LABEL).toEqual({ torbox: labelOf('torbox'), premiumize: labelOf('premiumize') });
  });

  it.each(CASES.map((c) => [`${c.provider}: ${c.name}`, c] as const))('%s', async (_name, c) => {
    const t = await preparingCall(c.provider, c.id, recorded(c.file, c.edit));
    expect(t.fault.thrown?.preparing?.provider).toBe(labelOf(c.provider));
  });
});

describe('the direct route never sends a detail', () => {
  it('a rate-limited answer from the archive on the direct route has no preparing member', async () => {
    const limited: Fixture[] = parseFixtureFile(
      JSON.stringify({
        format: 1,
        fixtures: [
          {
            request: { method: 'GET', url: `https://librivox.org/api/feed/audiobooks?format=json&extended=1&id=${RECORDING}` },
            response: { status: 429, headers: { 'content-type': 'application/json', 'retry-after': '45' }, body: { json: { error: 'busy' } } },
          },
        ],
      }),
      'limited',
    );
    const host = new MockHost({ manifest: MANIFEST, fixtures: limited, settings: { downloadRoute: 'direct', torboxApiKey: KEY } });
    const engine = await HarnessEngine.load(bundle, { entryPoints: ['search', 'getDetails', 'getDownload'], ...host.engineOptions() });
    open.push(engine);
    const fault = await engine.call('getDownload', [RECORDING]).then(
      () => undefined,
      (e: unknown) => e as PluginFault,
    );
    expect(fault?.thrown?.code).toBe('rate-limited');
    expect(fault?.thrown?.retryAfterSeconds).toBe(45);
    expect(fault?.thrown?.preparing).toBeUndefined();
    expect(JSON.stringify(fault?.thrown)).not.toContain('preparing');
  });
});

// Tasks 7.7 and 7.8: tablet runs of 2026-12-26 (Premiumize, 69 MB and 71 MB items). The provider reported from-peer figures
// to 99.8% / 100%, then spent 45 to 50 seconds on a step the recorder could not see, then `finished`. The app asks about every
// 30 seconds, so a check may never see 99% (7.8: it saw 31%, 89%, then an answer without a figure and the row said "Waiting
// ..." for the last minute). Rule: once ANY fetch figure above 0 (or a message about copying) has been seen for a transfer,
// later answers without a fetch figure carry the stage `finalising` ("Almost ready"), unless the provider itself says
// `queued`. A figure, even 0, is shown as it is. The sign is remembered as `reached`, the time of the last sign, in the plugin's
// storage record `debrid.<provider>.<item>`; after 30 minutes without a new sign the transfer is given up like a stalled one.
describe('almost ready (7.7, 7.8)', () => {
  const MIN = 60 * 1000;
  const peers = (progress: number) => premiumize({ status: 'running', progress, message: '0.30 KB/s from 0 peer, 69 MB of 69.1 MB,  7 mins left' });
  const second = (progress: number | null, message: string | null) => premiumize({ status: 'running', progress, message });
  const detail = (t: Thrown) => t.fault.thrown?.preparing;

  async function callOn(host: MockHost): Promise<Thrown> {
    const engine = await HarnessEngine.load(bundle, { entryPoints: ['search', 'getDetails', 'getDownload'], ...host.engineOptions() });
    open.push(engine);
    try {
      await engine.call('getDownload', [RECORDING]);
    } catch (e) {
      if (!(e instanceof PluginFault)) throw e;
      return { fault: e, host, everything: [e.message, e.detail, JSON.stringify(e.thrown ?? null)].join('\n') };
    }
    throw new Error('getDownload did not reject');
  }
  /** Each call is a fresh engine on the same storage (an app restart between every call, the plugin keeps no memory itself). */
  const again = (_provider: ProviderId, host: MockHost): Promise<Thrown> => callOn(host);
  async function hostFor(provider: ProviderId, storedId: string, answers: Fixture[], ageMs = 0): Promise<{ host: MockHost; clock: MockClock }> {
    const settings = { downloadRoute: provider, [provider === 'torbox' ? 'torboxApiKey' : 'premiumizeApiKey']: KEY };
    const clock = new MockClock();
    const host = new MockHost({ manifest: MANIFEST, clock, fixtures: [...archive(), ...answers], settings });
    await host.storage.set(`debrid.${provider}.${ITEM}`, { id: storedId, at: clock.now() - ageMs });
    return { host, clock };
  }
  const record = (host: MockHost, provider: ProviderId) => host.storage.get(`debrid.${provider}.${ITEM}`);
  const WAITING = (d: Record<string, unknown> | undefined) => d?.['progress'] === undefined && d?.['stage'] !== 'finalising' && d?.['stage'] !== 'queued';

  it('Premiumize: any figure above 0 is enough; a later answer without one says finalising, across restarts', async () => {
    const answers = [
      ...recorded('premiumize-status-running', peers(0.31)),
      ...recorded('premiumize-status-running', peers(0.89)),
      ...recorded('premiumize-status-running', second(null, null)), // the step the recorder could not see
      ...recorded('premiumize-status-running', second(0.5, 'Moving to the cloud')), // an unknown message, with a figure
      ...recorded('premiumize-status-queued'),
    ];
    const { host, clock } = await hostFor(PM, 'TEST-TRANSFER-1', answers);
    expect(detail(await again(PM, host))).toEqual({ provider: 'Premiumize', stage: 'fetching', progress: 0.31 });
    expect(await record(host, PM)).toMatchObject({ id: 'TEST-TRANSFER-1', reached: clock.now() });
    clock.advance(30 * 1000);
    expect(detail(await again(PM, host))).toEqual({ provider: 'Premiumize', stage: 'fetching', progress: 0.89 });
    clock.advance(30 * 1000);
    expect(detail(await again(PM, host))).toEqual({ provider: 'Premiumize', stage: 'finalising' });
    clock.advance(30 * 1000);
    expect(detail(await again(PM, host))).toEqual({ provider: 'Premiumize', stage: 'finalising' }); // 0.5 from an unknown message: no figure
    clock.advance(30 * 1000);
    expect(detail(await again(PM, host))).toEqual({ provider: 'Premiumize', stage: 'queued' }); // the provider's own queued is honest
  });

  it('a transfer that never showed a figure above 0 keeps "waiting": a figure of exactly 0 is no sign', async () => {
    const answers = [
      ...recorded('premiumize-status-running', peers(0)),
      ...recorded('premiumize-status-running', second(null, 'Loading torrent metadata')),
    ];
    const { host } = await hostFor(PM, 'TEST-TRANSFER-1', answers);
    expect(detail(await again(PM, host))).toEqual({ provider: 'Premiumize', stage: 'fetching', progress: 0 });
    expect(await record(host, PM)).not.toHaveProperty('reached');
    expect(detail(await again(PM, host))).toEqual({ provider: 'Premiumize', stage: 'fetching' });
  });

  it('a figure of exactly 0 after a sign is shown as 0, not as "almost ready"', async () => {
    const answers = [...recorded('premiumize-status-running', peers(0.4)), ...recorded('premiumize-status-running', peers(0))];
    const { host, clock } = await hostFor(PM, 'TEST-TRANSFER-1', answers);
    await again(PM, host);
    clock.advance(30 * 1000);
    expect(detail(await again(PM, host))).toEqual({ provider: 'Premiumize', stage: 'fetching', progress: 0 });
  });

  it('Premiumize: a message about copying files counts, at any figure', async () => {
    const answers = [...recorded('premiumize-status-copying'), ...recorded('premiumize-status-running', second(null, null))];
    const { host } = await hostFor(PM, 'TEST-TRANSFER-1', answers);
    expect(detail(await again(PM, host))).toEqual({ provider: 'Premiumize', stage: 'finalising' });
    expect(detail(await again(PM, host))).toEqual({ provider: 'Premiumize', stage: 'finalising' });
  });

  it('a figure that comes after a sign is still shown (a second fetch of its own)', async () => {
    const answers = [...recorded('premiumize-status-running', peers(0.995)), ...recorded('premiumize-status-running', peers(0.28))];
    const { host, clock } = await hostFor(PM, 'TEST-TRANSFER-1', answers);
    await again(PM, host);
    clock.advance(30 * 1000);
    expect(detail(await again(PM, host))).toEqual({ provider: 'Premiumize', stage: 'fetching', progress: 0.28 });
  });

  it('an old record with `reached: true` still reads as a sign seen', async () => {
    const { host } = await hostFor(PM, 'TEST-TRANSFER-1', recorded('premiumize-status-running', second(null, null)));
    await host.storage.set(`debrid.${PM}.${ITEM}`, { id: 'TEST-TRANSFER-1', at: Date.now(), reached: true });
    expect(detail(await again(PM, host))).toEqual({ provider: 'Premiumize', stage: 'finalising' });
  });

  it('TorBox: downloading at 5%, then a state of no figure, then uploading; its own queued stays queued', async () => {
    const answers = [
      ...recorded('torbox-status-running', torbox(4201, { state: 'downloading', progress: 0.05 })),
      ...recorded('torbox-status-running', torbox(4201, { state: 'paused', progress: 0.5 })), // a state the table does not name
      ...recorded('torbox-status-copying', torbox(4201, { state: 'uploading', finished: true, progress: 1 })),
      ...recorded('torbox-status-stalled', torbox(4201, { state: 'stalled (no seeds)', progress: 0 })),
    ];
    const { host, clock } = await hostFor(TB, '4201', answers);
    expect(detail(await again(TB, host))).toEqual({ provider: 'TorBox', stage: 'fetching', progress: 0.05 });
    clock.advance(30 * 1000);
    expect(detail(await again(TB, host))).toEqual({ provider: 'TorBox', stage: 'finalising' });
    clock.advance(30 * 1000);
    expect(detail(await again(TB, host))).toEqual({ provider: 'TorBox', stage: 'finalising' });
    clock.advance(30 * 1000);
    expect(detail(await again(TB, host))).toEqual({ provider: 'TorBox', stage: 'queued' });
  });

  it('TorBox: never a figure above 0, so "stalled" stays queued and an unnamed state has no stage', async () => {
    const answers = [
      ...recorded('torbox-status-stalled', torbox(4201, { state: 'stalled (no seeds)', progress: 0 })),
      ...recorded('torbox-status-stalled', torbox(4201, { state: 'paused', progress: 0 })),
    ];
    const { host } = await hostFor(TB, '4201', answers);
    expect(detail(await again(TB, host))).toEqual({ provider: 'TorBox', stage: 'queued' });
    expect(detail(await again(TB, host))).toEqual({ provider: 'TorBox' });
  });

  // Task 7.9: the tablet run of 2026-12-27 (TorBox, 41 MB item): 5% to 93% in 6.5 minutes, then `stalled (no seeds)` for good.
  describe('a fetch that stops part way (7.9)', () => {
    const fetching = (progress: number) => recorded('torbox-status-running', torbox(4208, { state: 'downloading', progress }));
    const stuck = () => recorded('torbox-status-stalled-partial');
    const STOPPED = { provider: 'TorBox', stage: 'queued', progress: 0.936085 };

    it('the recorded run: every figure is shown and the last one stays while it is stopped', async () => {
      const run = [0.05, 0.13, 0.22, 0.35, 0.51, 0.66, 0.75, 0.81, 0.93];
      const { host, clock } = await hostFor(TB, '4208', [...run.flatMap(fetching), ...stuck()]);
      for (const progress of run) {
        expect(detail(await again(TB, host))).toEqual({ provider: 'TorBox', stage: 'fetching', progress });
        clock.advance(43 * 1000);
      }
      for (let i = 0; i < 5; i += 1) {
        expect(detail(await again(TB, host))).toEqual(STOPPED);
        clock.advance(30 * 1000);
      }
    });

    it('it goes on when somebody shares the rest', async () => {
      const { host, clock } = await hostFor(TB, '4208', [...stuck(), ...fetching(0.97)]);
      expect(detail(await again(TB, host))).toEqual(STOPPED);
      clock.advance(30 * 1000);
      expect(detail(await again(TB, host))).toEqual({ provider: 'TorBox', stage: 'fetching', progress: 0.97 });
    });

    it('the plugin does not give it up: after "Try again", and after hours with the app closed, the row still says stopped', async () => {
      const { host, clock } = await hostFor(TB, '4208', [...fetching(0.93), ...stuck()]);
      await again(TB, host);
      for (const wait of [29 * MIN, 29 * MIN, 5 * 60 * MIN]) {
        clock.advance(wait);
        expect(detail(await again(TB, host))).toEqual(STOPPED);
      }
      expect(await record(host, TB)).toMatchObject({ id: '4208' });
    });

    it('stalled at 0 is still given up after 10 minutes', async () => {
      const { host } = await hostFor(TB, '4207', recorded('torbox-status-stalled'), 11 * MIN);
      expect((await again(TB, host)).fault.thrown?.code).toBe('network');
    });
  });

  describe('the time limit', () => {
    it('after one early figure and nothing else, the row stays "Almost ready" for 30 minutes, then the transfer is given up', async () => {
      const answers = [...recorded('premiumize-status-running', peers(0.03)), ...recorded('premiumize-status-running', second(null, null))];
      const { host, clock } = await hostFor(PM, 'TEST-TRANSFER-1', answers);
      await again(PM, host);
      clock.advance(29 * MIN + 30 * 1000);
      expect(detail(await again(PM, host))).toEqual({ provider: 'Premiumize', stage: 'finalising' });
      clock.advance(60 * 1000); // 30 min 30 s after the last sign
      const t = await again(PM, host);
      expect(t.fault.thrown?.code).toBe('network');
      expect(t.fault.thrown?.preparing).toBeUndefined();
      expect(t.fault.message).toContain('could not fetch this recording');
      expect(await record(host, PM)).toBeNull(); // forgotten: a new tap starts over
      expect(t.host.calls.length).toBeGreaterThan(0);
    });

    it('every new sign starts the 30 minutes again', async () => {
      const answers = [
        ...recorded('premiumize-status-running', peers(0.03)),
        ...recorded('premiumize-status-running', peers(0.5)),
        ...recorded('premiumize-status-running', second(null, null)),
      ];
      const { host, clock } = await hostFor(PM, 'TEST-TRANSFER-1', answers);
      await again(PM, host);
      clock.advance(25 * MIN);
      await again(PM, host); // a figure 25 minutes later
      clock.advance(25 * MIN); // 50 minutes after the first sign, 25 after the last
      expect(detail(await again(PM, host))).toEqual({ provider: 'Premiumize', stage: 'finalising' });
    });

    it('a transfer that never showed a sign is still called stalled after 10 minutes', async () => {
      const { host } = await hostFor(PM, 'TEST-TRANSFER-1', recorded('premiumize-status-queued', second(0, null)), 11 * MIN);
      const t = await again(PM, host);
      expect(t.fault.thrown?.code).toBe('network');
      expect(t.fault.thrown?.preparing).toBeUndefined();
    });

    it('a transfer that showed a sign is not called stalled after 10 minutes', async () => {
      const { host } = await hostFor(PM, 'TEST-TRANSFER-1', recorded('premiumize-status-running', second(0, 'File 1 of 3 uploaded')), 11 * MIN);
      expect(detail(await again(PM, host))).toEqual({ provider: 'Premiumize', stage: 'finalising' });
    });
  });

  it('a failing storage write: the answer is still right, one warning, and the next sign tries again', async () => {
    const answers = [...recorded('premiumize-status-running', peers(0.4)), ...recorded('premiumize-status-running', second(null, null)), ...recorded('premiumize-status-running', peers(0.6))];
    const { host, clock } = await hostFor(PM, 'TEST-TRANSFER-1', answers);
    const real = host.storage.set.bind(host.storage);
    let failing = true;
    // Not async: the harness answers `storage.set` directly, so only a throw reaches the plugin as a failed write.
    (host.storage as { set: unknown }).set = (key: string, value: unknown) => {
      if (failing && key.startsWith('debrid.')) throw new Error('quota');
      return real(key, value as never);
    };
    const first = await again(PM, host);
    expect(detail(first)).toEqual({ provider: 'Premiumize', stage: 'fetching', progress: 0.4 }); // the answer does not depend on the write
    expect(await record(host, PM)).not.toHaveProperty('reached');
    expect(host.log.entries.filter((e) => e.message.includes('could not be kept'))).toHaveLength(1);
    clock.advance(30 * 1000);
    expect(detail(await again(PM, host))).toEqual({ provider: 'Premiumize', stage: 'fetching' }); // forgotten: waiting, honest about the lost memory
    failing = false;
    clock.advance(30 * 1000);
    await again(PM, host);
    expect(await record(host, PM)).toMatchObject({ reached: clock.now() });
  });

  it('the stored record holds only { id, at } and the one number', async () => {
    const { host } = await hostFor(PM, 'TEST-TRANSFER-1', recorded('premiumize-status-running', peers(0.2)));
    await again(PM, host);
    expect(Object.keys((await record(host, PM)) as object).sort()).toEqual(['at', 'id', 'reached']);
  });

  // The two tablet recordings of 2026-12-26 (Premiumize every 2 s), replayed with the app's checks every 30 s at every offset.
  describe('the recorded timelines, with the checks at every offset', () => {
    interface Sample {
      /** Seconds from the first sample. */
      t: number;
      progress: number | null;
      message: string | null;
    }
    const from = (seconds: number[], progress: number[]): Sample[] => seconds.map((t, i) => ({ t, progress: progress[i] as number, message: '1,073.09 KB/s from 0 peer, 64.1 MB of 71.4 MB,  7 seconds left' }));
    // 71 MB item (dbr707-pm.log): from peers 07:32:36 to 07:33:51, then no entry for the recorder until `finished` 07:34:36.
    const T1 = from(
      [0, 2, 5, 7, 9, 12, 14, 16, 19, 21, 23, 26, 28, 30, 32, 35, 38, 40, 42, 45, 47, 49, 52, 54, 57, 59, 62, 64, 66, 69, 72, 74, 77, 79, 81, 84, 87],
      [0, 0, 0, 0, 0, 0.032, 0.032, 0.12, 0.12, 0.22, 0.22, 0.22, 0.31, 0.31, 0.48, 0.48, 0.48, 0.63, 0.63, 0.69, 0.69, 0.69, 0.78, 0.78, 0.9, 0.9, 0.96, 0.96, 0.96, 0.99, 0.99, 1, 1, 1, 1, 1, 1],
    );
    const FINISHED_AT1 = 120; // `finished` 07:34:36: 120 s after the first sample
    // 69 MB item (pm-timeline.log): peers to 99.8% at 33 s, the next lines 43 s later `finished`.
    const T2 = from([0, 3, 5, 8, 10, 12, 15, 18, 21, 23, 25, 27, 30, 33], [0, 0, 0.06, 0.06, 0.06, 0.06, 0.2, 0.4, 0.7, 0.98, 0.98, 0.99, 0.992, 0.998]);
    const FINISHED_AT2 = 76;

    /** What the provider answered at second `t`: the last sample at or before it, else the unseen step (a running answer with no figure). */
    const answerAt = (samples: Sample[], finishedAt: number, t: number) => {
      const last = [...samples].reverse().find((s) => s.t <= t);
      const lastT = samples[samples.length - 1]?.t ?? 0;
      if (last === undefined || t > lastT + 1) return second(null, null);
      return peers(last.progress ?? 0);
    };

    for (const [name, samples, finishedAt] of [['71 MB item', T1, FINISHED_AT1], ['69 MB item', T2, FINISHED_AT2]] as const) {
      it(`${name}: whatever the offset of the 30 s checks, the row never says waiting once a figure was shown`, async () => {
        for (let offset = 0; offset < 30; offset += 1) {
          const checks: number[] = [];
          for (let t = offset; t < finishedAt - 1; t += 30) checks.push(t);
          const answers = checks.flatMap((t) => recorded('premiumize-status-running', answerAt(samples, finishedAt, t)));
          const { host, clock } = await hostFor(PM, 'TEST-TRANSFER-1', answers);
          let shownAFigure = false;
          let last = 0;
          for (const t of checks) {
            clock.advance((t - last) * 1000);
            last = t;
            const d = detail(await again(PM, host)) as Record<string, unknown>;
            // A figure above 0 shown now or earlier: never the plain waiting row.
            if (typeof d['progress'] === 'number' && d['progress'] > 0) shownAFigure = true;
            else if (shownAFigure) expect(WAITING(d), `offset ${offset}, check at ${t}s: ${JSON.stringify(d)}`).toBe(false);
            if (shownAFigure && typeof d['progress'] !== 'number') expect(d['stage']).toBe('finalising');
          }
        }
      }, 120_000);
    }

    it('TorBox: the same shape, 5% then answers without a figure until it is present', async () => {
      for (let offset = 0; offset < 30; offset += 10) {
        const checks = [offset, offset + 30, offset + 60, offset + 90];
        const answers = [
          ...recorded('torbox-status-running', torbox(4201, { state: 'downloading', progress: 0.05 })),
          ...recorded('torbox-status-copying', torbox(4201, { state: 'uploading', finished: true, progress: 1 })),
          ...recorded('torbox-status-copying', torbox(4201, { state: 'uploading', finished: true, progress: 1 })),
          ...recorded('torbox-status-running', torbox(4201, { state: 'metaDL', progress: 0.98 })),
        ];
        const { host, clock } = await hostFor(TB, '4201', answers);
        let last = 0;
        const stages: Array<string | undefined> = [];
        for (const t of checks) {
          clock.advance((t - last) * 1000);
          last = t;
          const d = detail(await again(TB, host));
          stages.push(d?.stage);
        }
        expect(stages, `offset ${offset}`).toEqual(['fetching', 'finalising', 'finalising', 'queued']);
      }
    }, 120_000);
  });
});
