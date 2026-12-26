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
  { name: 'stalled with a fraction of 0.25: no figure (7.6: only fetching shows one)', provider: TB, file: 'torbox-status-stalled', edit: torbox(4207, { state: 'stalled (no seeds)', progress: 0.25 }), id: '4207', handBuilt: true, expected: { provider: 'TorBox', stage: 'queued' }, percentInMessage: '25%' },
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

// Task 7.7: from the tablet run of 2026-12-26 a Premiumize transfer ran 0 to 99.8% ("0.30 KB/s from 0 peer, 69 MB of 69.1 MB")
// and then spent about 45 seconds on a second step, whose message was not recorded, before `finished`. Once the fetch has
// reached 99% (or a message names files being copied) later answers without a fetch figure say `finalising`, so the row reads
// "Almost ready". The memory is `reached` in the stored transfer record (`debrid.<provider>.<item>`): it survives a restart.
describe('almost ready (7.7)', () => {
  const peers = (progress: number) => premiumize({ status: 'running', progress, message: '0.30 KB/s from 0 peer, 69 MB of 69.1 MB,  7 mins left' });
  const second = (progress: number | null, message: string | null) => premiumize({ status: 'running', progress, message });
  const stage = (t: Thrown) => t.fault.thrown?.preparing;

  /** A getDownload on `host`'s storage with a fresh engine (a restart when the host is reused). */
  async function again(provider: ProviderId, host: MockHost): Promise<Thrown> {
    const engine = await HarnessEngine.load(bundle, { entryPoints: ['search', 'getDetails', 'getDownload'], ...host.engineOptions() });
    open.push(engine);
    try {
      await engine.call('getDownload', [RECORDING]);
    } catch (e) {
      if (!(e instanceof PluginFault)) throw e;
      return { fault: e, host, everything: [e.message, e.detail, JSON.stringify(e.thrown ?? null)].join('\n') };
    }
    throw new Error(`${provider} getDownload did not reject`);
  }
  /** The host for a run of calls: every answer in `answers` is used once, in order. */
  async function hostFor(provider: ProviderId, storedId: string, answers: Fixture[], ageMs = 0): Promise<MockHost> {
    const settings = { downloadRoute: provider, [provider === 'torbox' ? 'torboxApiKey' : 'premiumizeApiKey']: KEY };
    const clock = new MockClock();
    const host = new MockHost({ manifest: MANIFEST, clock, fixtures: [...archive(), ...answers], settings });
    await host.storage.set(`debrid.${provider}.${ITEM}`, { id: storedId, at: clock.now() - ageMs });
    return host;
  }
  const record = (host: MockHost, provider: ProviderId) => host.storage.get(`debrid.${provider}.${ITEM}`);

  it('Premiumize: the fetch figure shows, then answers without one say finalising, across a restart', async () => {
    const answers = [
      ...recorded('premiumize-status-running', peers(0.998)),
      ...recorded('premiumize-status-running', second(0.998, 'Moving to the cloud')), // an unknown message: the second step
      ...recorded('premiumize-status-running', second(null, null)),
      ...recorded('premiumize-status-queued'), // even a status word of an earlier stage
    ];
    const host = await hostFor(PM, 'TEST-TRANSFER-1', answers);
    expect(stage(await again(PM, host))).toEqual({ provider: 'Premiumize', stage: 'fetching', progress: 0.998 });
    expect(await record(host, PM)).toMatchObject({ id: 'TEST-TRANSFER-1', reached: true });
    expect(stage(await again(PM, host))).toEqual({ provider: 'Premiumize', stage: 'finalising' }); // a fresh engine: a restart
    expect(stage(await again(PM, host))).toEqual({ provider: 'Premiumize', stage: 'finalising' });
    expect(stage(await again(PM, host))).toEqual({ provider: 'Premiumize', stage: 'finalising' });
  });

  it('Premiumize: before 99% an answer without a figure keeps its stage, and 98% does not count', async () => {
    const answers = [
      ...recorded('premiumize-status-running', peers(0.98)),
      ...recorded('premiumize-status-running', second(0.98, 'Moving to the cloud')),
    ];
    const host = await hostFor(PM, 'TEST-TRANSFER-1', answers);
    expect(stage(await again(PM, host))).toEqual({ provider: 'Premiumize', stage: 'fetching', progress: 0.98 });
    expect(await record(host, PM)).not.toHaveProperty('reached');
    expect(stage(await again(PM, host))).toEqual({ provider: 'Premiumize', stage: 'fetching' });
  });

  it('Premiumize: a message about copying files counts, at any figure', async () => {
    const answers = [...recorded('premiumize-status-copying'), ...recorded('premiumize-status-running', second(null, null))];
    const host = await hostFor(PM, 'TEST-TRANSFER-1', answers);
    expect(stage(await again(PM, host))).toEqual({ provider: 'Premiumize', stage: 'finalising' });
    expect(await record(host, PM)).toMatchObject({ reached: true });
    expect(stage(await again(PM, host))).toEqual({ provider: 'Premiumize', stage: 'finalising' });
  });

  it('Premiumize: a figure from peers after the fetch was over is still shown (a second fetch of its own)', async () => {
    const answers = [...recorded('premiumize-status-running', peers(0.995)), ...recorded('premiumize-status-running', peers(0.28))];
    const host = await hostFor(PM, 'TEST-TRANSFER-1', answers);
    await again(PM, host);
    expect(stage(await again(PM, host))).toEqual({ provider: 'Premiumize', stage: 'fetching', progress: 0.28 });
  });

  it('a transfer whose fetch is over is not called stalled, however long it was added ago', async () => {
    const answers = recorded('premiumize-status-running', second(0, 'File 1 of 3 uploaded'));
    const host = await hostFor(PM, 'TEST-TRANSFER-1', answers, 11 * 60 * 1000);
    expect(stage(await again(PM, host))).toEqual({ provider: 'Premiumize', stage: 'finalising' });
  });

  it('a transfer that never started is still called stalled after 10 minutes', async () => {
    const host = await hostFor(PM, 'TEST-TRANSFER-1', recorded('premiumize-status-queued', second(0, null)), 11 * 60 * 1000);
    const t = await again(PM, host);
    expect(t.fault.thrown?.code).toBe('network');
    expect(t.fault.thrown?.preparing).toBeUndefined();
  });

  it('TorBox: downloading at 99.5%, then a state of an earlier stage, then uploading', async () => {
    const answers = [
      ...recorded('torbox-status-running', torbox(4201, { state: 'downloading', progress: 0.995 })),
      ...recorded('torbox-status-stalled', torbox(4201, { state: 'stalled (no seeds)', progress: 0 })),
      ...recorded('torbox-status-copying', torbox(4201, { state: 'uploading', finished: true, progress: 1 })),
    ];
    const host = await hostFor(TB, '4201', answers);
    expect(stage(await again(TB, host))).toEqual({ provider: 'TorBox', stage: 'fetching', progress: 0.995 });
    expect(stage(await again(TB, host))).toEqual({ provider: 'TorBox', stage: 'finalising' });
    expect(stage(await again(TB, host))).toEqual({ provider: 'TorBox', stage: 'finalising' });
  });

  it('TorBox: a figure below 99% leaves a later "stalled" as queued', async () => {
    const answers = [
      ...recorded('torbox-status-running', torbox(4201, { state: 'downloading', progress: 0.5 })),
      ...recorded('torbox-status-stalled', torbox(4201, { state: 'stalled (no seeds)', progress: 0 })),
    ];
    const host = await hostFor(TB, '4201', answers);
    await again(TB, host);
    expect(stage(await again(TB, host))).toEqual({ provider: 'TorBox', stage: 'queued' });
  });

  it('the stored record holds only what it held before, plus the one flag', async () => {
    const host = await hostFor(PM, 'TEST-TRANSFER-1', recorded('premiumize-status-running', peers(0.999)));
    await again(PM, host);
    expect(Object.keys((await record(host, PM)) as object).sort()).toEqual(['at', 'id', 'reached']);
  });
});

