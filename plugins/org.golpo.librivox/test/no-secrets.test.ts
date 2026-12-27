// No secret escapes the debrid route (DBR-407, add-librivox-debrid 4.7, design D10 and D12). Every flow of BOTH real
// providers runs through the plugin's real entry (src/index.ts) on the scrubbed fixtures in fixtures/debrid, once with
// the placeholder key TEST-KEY and once with a key whose characters change under percent-encoding. In each flow the
// test captures:
//   - every log entry as the plugin wrote it (before the host's redaction) and as the host kept it;
//   - every thrown error: message, detail, the thrown record (code, reason, retryAfterSeconds, ...), String(), stack;
//   - every host.storage key and value the plugin wrote or removed;
//   - the returned descriptor without its file URLs;
//   - every request: URL, headers and body.
// It fails when any capture holds the key (as typed, percent-encoded, form-encoded, base64, base64url, hex), a download
// link or its query, a request URL, a provider transfer/torrent/folder/file id, or an account detail of the fixture
// answers. The one allowed place for the transfer id is the stored `{ id, at }` under `debrid.<provider>.<identifier>`.
// Every request carrying the key must go to the provider's API host only.
//
// The flows are a table (FLOWS). A guard at the end fails when a fixture file exists that no flow consumes, so a new
// recorded answer cannot be added without being scanned. Negative controls prove that each check catches a leak: pure
// scanner cases, and a deliberately leaking provider (test/support/leaky-provider.ts) through the same capture.
//
// Fixture transforms, done at load time only (the files stay as committed):
//   - the placeholder info hash 1111...4444 becomes the real info hash of the test torrent the route fetches;
//   - with the second key, `Bearer TEST-KEY` and `token=TEST-KEY` carry that key (percent-encoded in URLs);
//   - TorBox file ids 1, 2, 3 become 880001, 880002, 880003, so that a leaked file id is findable as text;
//   - a flow may edit a copy (another id, an empty list, a request URL), named in the table.
import { createHash } from 'node:crypto';
import { readdirSync, readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeAll, describe, expect, it } from 'vitest';
import { bundlePlugin, type Fixture, HarnessEngine, type HarnessLogEntry, MockClock, MockHost, parseFixtureFile, PluginFault } from '@golpoaudio/plugin-sdk';

const DIR = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const DEBRID = join(DIR, 'fixtures/debrid');
const MANIFEST = JSON.parse(readFileSync(join(DIR, 'manifest.json'), 'utf8')) as { permissions: { network: string[] } };
const ENTRY_POINTS = ['search', 'getDetails', 'getDownload'];

const PLAIN_KEY = 'TEST-KEY';
/** Every character class that changes under percent-, form- or base64 encoding; ASCII only (it goes in a header). */
const ODD_KEY = 'pk/+Q=7&%Z?#@:x y~';
const KEYS = [PLAIN_KEY, ODD_KEY] as const;

const RECORDING = '9001';
const ITEM = 'beacon_test_librivox';
const FEED_URL = `https://librivox.org/api/feed/audiobooks?format=json&extended=1&id=${RECORDING}`;
const META_URL = `https://archive.org/metadata/${ITEM}`;
const TORRENT_URL = `https://archive.org/download/${ITEM}/${ITEM}_archive.torrent`;
const INFO = 'd6:lengthi5e4:name1:x12:piece lengthi16e6:pieces20:AAAAAAAAAAAAAAAAAAAAe';
const TORRENT = Buffer.from(`d8:announce3:foo4:info${INFO}e`);
const HASH = createHash('sha1').update(INFO).digest('hex');
const PLACEHOLDER_HASH = '1111111111222222222233333333334444444444';
const FILE_ID_OFFSET = 880_000;
const FILES = [
  { name: `${ITEM}_01_64kb.mp3`, size: 1048576 },
  { name: `${ITEM}_02_64kb.mp3`, size: 2097152 },
  { name: `${ITEM}_03_64kb.mp3`, size: 3145728 },
];
const TB = 'https://api.torbox.app/v1/api/torrents';
const PM = 'https://www.premiumize.me/api';
const API_HOST = { torbox: 'api.torbox.app', premiumize: 'www.premiumize.me' } as const;
const KEY_SETTING = { torbox: 'torboxApiKey', premiumize: 'premiumizeApiKey' } as const;
type Provider = keyof typeof API_HOST;

// ------------------------------------------------------------------------------------------------ fixtures

type Json = Record<string, any>;
interface Doc {
  format: number;
  fixtures: Array<{ request: Json; response?: Json; failure?: Json }>;
}
const isRecord = (v: unknown): v is Json => typeof v === 'object' && v !== null && !Array.isArray(v);
const inner = (text: string): string => JSON.stringify(text).slice(1, -1);

/** TorBox file ids 1..3 become 880001..880003 in `files[].id`, `file_ids` and `file_id`. */
function distinctFileIds(value: unknown, name?: string): unknown {
  if (Array.isArray(value)) {
    if (name === 'file_ids') return value.map((n) => (typeof n === 'number' ? n + FILE_ID_OFFSET : n));
    if (name === 'files') for (const f of value) if (isRecord(f) && typeof f['id'] === 'number') f['id'] += FILE_ID_OFFSET;
    return value.map((x) => distinctFileIds(x));
  }
  if (isRecord(value)) {
    for (const [k, x] of Object.entries(value)) value[k] = k === 'file_id' && typeof x === 'number' ? x + FILE_ID_OFFSET : distinctFileIds(x, k);
  }
  return value;
}

/** A debrid fixture file for `key`, transformed as the file header says, then edited by the flow. */
function debridDoc(file: string, key: string, edit?: (d: Doc) => void): Doc {
  let text = readFileSync(join(DEBRID, `${file}.json`), 'utf8');
  text = text.split(PLACEHOLDER_HASH).join(HASH);
  text = text.split('Bearer TEST-KEY').join(`Bearer ${inner(key)}`);
  text = text.split('token=TEST-KEY').join(`token=${inner(encodeURIComponent(key))}`);
  if (key !== PLAIN_KEY && text.includes(PLAIN_KEY)) throw new Error(`${file}: a TEST-KEY the transform does not know`);
  const doc = JSON.parse(text) as Doc;
  if (file.startsWith('torbox-')) distinctFileIds(doc);
  edit?.(doc);
  return doc;
}

const answer = (status: number, json: unknown) => ({ status, headers: { 'content-type': 'application/json' }, body: { json } });
const inlineDoc = (entries: Doc['fixtures']): Doc => ({ format: 1, fixtures: entries });

type Archive = 'normal' | 'missing-file' | 'size-mismatch';
type TorrentAnswer = 'ok' | 'missing' | 'unreadable';

/** The catalogue record, the archive metadata and the torrent of the test item (the direct route's side). */
function archiveDoc(archive: Archive, torrent: TorrentAnswer): Doc {
  const files = FILES.map((f, i) => ({
    name: archive === 'missing-file' && i === 2 ? `${ITEM}_03_64kb_b.mp3` : f.name,
    size: archive === 'size-mismatch' && i === 1 ? f.size + 1 : f.size,
  }));
  const sections = files.map((f, i) => ({ section_number: String(i + 1), title: `Lesson ${i + 1}`, listen_url: `https://archive.org/download/${ITEM}/${f.name}`, playtime: '60' }));
  const torrentResponse =
    torrent === 'ok'
      ? { status: 200, body: { base64: TORRENT.toString('base64') } }
      : torrent === 'missing'
        ? { status: 404, body: 'not found' }
        : { status: 200, body: { base64: Buffer.from('<html>no torrent</html>').toString('base64') } };
  return inlineDoc([
    { request: { method: 'GET', url: FEED_URL }, response: answer(200, { books: [{ id: RECORDING, title: 'Beacon (fixture)', url_iarchive: `https://archive.org/details/${ITEM}`, sections }] }) },
    { request: { method: 'GET', url: META_URL }, response: answer(200, { metadata: { identifier: ITEM }, files: files.map((f) => ({ name: f.name, size: String(f.size), format: '64Kbps MP3' })) }) },
    { request: { method: 'GET', url: TORRENT_URL }, response: torrentResponse },
  ]);
}

// Edits a flow may apply to its copy of a fixture.
const first = (d: Doc) => d.fixtures[0] as { request: Json; response: Json };
const retarget = (url: string) => (d: Doc) => {
  first(d).request['url'] = url;
};
/** The Premiumize file links on an unlisted server, each with the flow's key in the form `form` gives it. */
const premiumizeLinksWith = (form: (key: string) => string) => (d: Doc) => {
  const key = String(first(d).request['headers'].authorization).replace(/^Bearer /, '');
  for (const f of first(d).response['body'].json.content) f.link = `https://node.example/dl/${f.name}?k=${form(key)}`;
};
const torboxAddId = (id: number) => (d: Doc) => {
  first(d).response['body'].json.data.torrent_id = id;
};
const premiumizeAddId = (id: string) => (d: Doc) => {
  first(d).response['body'].json.id = id;
};
const torboxItemId = (id: number) => (d: Doc) => {
  first(d).request['url'] = `${TB}/myitem?id=${id}&bypass_cache=true`;
  first(d).response['body'].json.data.id = id;
};
const torboxLinksOf = (id: number) => (d: Doc) => {
  first(d).request['url'] = String(first(d).request['url']).replace(/torrent_id=\d+/, `torrent_id=${id}`);
};
const torboxNoProgress = (d: Doc) => {
  first(d).response['body'].json.data.progress = 0;
};
const premiumizeTransfers = (edit: (transfers: Json[]) => unknown) => (d: Doc) => {
  const body = first(d).response['body'].json;
  body.transfers = edit(body.transfers as Json[]);
};
const premiumizeFolder = (folder: string) => premiumizeTransfers((t) => t.map((x) => ({ ...x, folder_id: folder })));

// ------------------------------------------------------------------------------------------------ flows

interface Use {
  file: string;
  edit?: (d: Doc) => void;
  /** What the edit does, for the reader. */
  edited?: string;
}
interface Flow {
  name: string;
  provider: Provider;
  uses: Use[];
  /** Inline answers that no recorded file has (a transport failure). */
  failures?: string[];
  stored?: { id: string; ageMs?: number };
  archive?: Archive;
  torrent?: TorrentAnswer;
  /** `direct`: route direct with the key set; `other-key`: the provider's route with only the other provider's key. */
  settings?: 'direct' | 'other-key';
  /** Two calls, the second after the links expired. */
  refresh?: boolean;
  expect: { code?: string; message?: RegExp; retry?: number; descriptor?: boolean; storedAfter?: string | null; warns?: number; reason?: string };
}

const u = (file: string, edit?: (d: Doc) => void, edited?: string): Use => ({ file, ...(edit ? { edit } : {}), ...(edited ? { edited } : {}) });
const STALE = 11 * 60 * 1000;

const TORBOX: Flow[] = [
  { name: 'fresh add, not cached', provider: 'torbox', uses: [u('torbox-find-miss'), u('torbox-cache-miss'), u('torbox-add'), u('torbox-status-running')], expect: { code: 'rate-limited', retry: 30, message: /40%/, storedAfter: '4201' } },
  {
    name: 'fresh add, cached',
    provider: 'torbox',
    uses: [u('torbox-find-miss'), u('torbox-cache-hit'), u('torbox-add', torboxAddId(4203), 'the add answers the ready id'), u('torbox-status-ready'), u('torbox-links')],
    expect: { descriptor: true, storedAfter: '4203' },
  },
  { name: 'already in the account', provider: 'torbox', uses: [u('torbox-find-hit'), u('torbox-status-running')], expect: { code: 'rate-limited', retry: 30, storedAfter: '4201' } },
  { name: 'stored id ready', provider: 'torbox', stored: { id: '4203' }, uses: [u('torbox-status-ready'), u('torbox-links')], expect: { descriptor: true, storedAfter: '4203' } },
  { name: 'stored id ready, refreshed after expiry', provider: 'torbox', stored: { id: '4203' }, refresh: true, uses: [u('torbox-status-ready'), u('torbox-links')], expect: { descriptor: true, storedAfter: '4203' } },
  { name: 'running', provider: 'torbox', stored: { id: '4201' }, uses: [u('torbox-status-running')], expect: { code: 'rate-limited', retry: 30, message: /40%/, storedAfter: '4201' } },
  { name: 'finished but still copying', provider: 'torbox', stored: { id: '4202' }, uses: [u('torbox-status-copying')], expect: { code: 'rate-limited', retry: 30, storedAfter: '4202' } },
  { name: 'stalled, accepted but nothing moving', provider: 'torbox', stored: { id: '4207' }, uses: [u('torbox-status-stalled')], expect: { code: 'rate-limited', retry: 30, storedAfter: '4207' } },
  { name: 'stalled part way', provider: 'torbox', stored: { id: '4208' }, uses: [u('torbox-status-stalled-partial')], expect: { code: 'rate-limited', retry: 30, message: /94%/, storedAfter: '4208' } },
  { name: 'failed', provider: 'torbox', stored: { id: '4300' }, uses: [u('torbox-status-failed')], expect: { code: 'network', message: /TorBox could not fetch this recording/, storedAfter: null } },
  { name: 'stalled at 0% for 10 minutes', provider: 'torbox', stored: { id: '4201', ageMs: STALE }, uses: [u('torbox-status-running', torboxNoProgress, 'progress 0')], expect: { code: 'network', storedAfter: null } },
  {
    name: 'missing id, added again',
    provider: 'torbox',
    stored: { id: '4404' },
    uses: [u('torbox-status-missing'), u('torbox-find-miss'), u('torbox-cache-miss'), u('torbox-add'), u('torbox-status-running')],
    expect: { code: 'rate-limited', storedAfter: '4201' },
  },
  { name: 'missing file', provider: 'torbox', stored: { id: '4203' }, archive: 'missing-file', uses: [u('torbox-status-ready')], expect: { code: 'not-entitled', message: /lacks the file/ } },
  { name: 'size mismatch', provider: 'torbox', stored: { id: '4203' }, archive: 'size-mismatch', uses: [u('torbox-status-ready')], expect: { code: 'network', message: /does not match archive\.org/ } },
  // DBR-603: TorBox's cached copy, or the item in the account, is one zip; the reason reaches the activity log too.
  { name: 'cached copy is one zip', provider: 'torbox', uses: [u('torbox-find-miss'), u('torbox-cache-hit-zip')], expect: { code: 'not-entitled', message: /only as one archive file \(beacon_test_librivox\.zip\)/, storedAfter: null, warns: 1 } },
  { name: 'stored item is one zip', provider: 'torbox', stored: { id: '4205' }, uses: [u('torbox-status-ready-zip')], expect: { code: 'not-entitled', message: /only as one archive file/, storedAfter: '4205', warns: 1 } },
  { name: 'stored item of separate files', provider: 'torbox', stored: { id: '4206' }, uses: [u('torbox-status-ready-separate'), u('torbox-links', torboxLinksOf(4206), 'the links of item 4206')], expect: { descriptor: true, storedAfter: '4206', warns: 0 } },
  {
    name: 'unlisted link host',
    provider: 'torbox',
    stored: { id: '4204' },
    uses: [u('torbox-status-ready', torboxItemId(4204), 'the ready item as id 4204'), u('torbox-links-unlisted-region')],
    expect: { descriptor: true, storedAfter: '4204', warns: 0 },
  },
  { name: 'bad key', provider: 'torbox', uses: [u('torbox-account-bad-key', retarget(`${TB}/mylist?bypass_cache=true`), 'the 401 BAD_TOKEN answer on the first call')], expect: { code: 'auth-required' } },
  { name: 'quota (slots full)', provider: 'torbox', uses: [u('torbox-find-miss'), u('torbox-cache-miss'), u('torbox-add-quota')], expect: { code: 'not-entitled' } },
  { name: 'rate limit', provider: 'torbox', uses: [u('torbox-find-miss'), u('torbox-cache-miss'), u('torbox-add-rate-limited')], expect: { code: 'rate-limited', retry: 45 } },
  { name: '5xx', provider: 'torbox', stored: { id: '4500' }, uses: [u('torbox-status-server-error')], expect: { code: 'network' } },
  {
    name: 'wrong-shaped answer',
    provider: 'torbox',
    uses: [u('torbox-find-miss', (d) => void (first(d).response['body'].json.data = { not: 'a list' }), 'data is not a list')],
    expect: { code: 'network' },
  },
  { name: 'offline', provider: 'torbox', uses: [], failures: [`${TB}/mylist?bypass_cache=true`], expect: { code: 'network', reason: 'offline' } },
  {
    name: 'request cap overrun',
    provider: 'torbox',
    uses: [u('torbox-find-miss'), u('torbox-cache-miss'), u('torbox-add', torboxAddId(4404), 'the add answers an id that is missing'), u('torbox-status-missing')],
    expect: { code: 'network', message: /more than 8/ },
  },
  { name: 'archive has no torrent', provider: 'torbox', torrent: 'missing', uses: [], expect: { code: 'not-entitled' } },
  { name: 'archive torrent unreadable', provider: 'torbox', torrent: 'unreadable', uses: [], expect: { code: 'network' } },
  { name: 'only the other key set', provider: 'torbox', settings: 'other-key', uses: [], expect: { code: 'auth-required' } },
  { name: 'route direct with the key set', provider: 'torbox', settings: 'direct', uses: [], expect: { descriptor: true } },
];

const emptyList = u('premiumize-status-running', premiumizeTransfers(() => []), 'an account with no transfers');
const PREMIUMIZE: Flow[] = [
  { name: 'fresh add, not cached', provider: 'premiumize', uses: [emptyList, u('premiumize-cache-miss'), u('premiumize-add'), u('premiumize-status-running')], expect: { code: 'rate-limited', retry: 30, message: /40%/, storedAfter: 'TEST-TRANSFER-1' } },
  {
    name: 'fresh add, cached',
    provider: 'premiumize',
    uses: [emptyList, u('premiumize-cache-hit'), u('premiumize-add'), u('premiumize-status-finished'), u('premiumize-files')],
    expect: { descriptor: true, storedAfter: 'TEST-TRANSFER-1' },
  },
  { name: 'already in the account', provider: 'premiumize', uses: [u('premiumize-status-finished'), u('premiumize-files')], expect: { descriptor: true, storedAfter: 'TEST-TRANSFER-1' } },
  { name: 'stored id ready', provider: 'premiumize', stored: { id: 'TEST-TRANSFER-1' }, uses: [u('premiumize-status-finished'), u('premiumize-files')], expect: { descriptor: true, storedAfter: 'TEST-TRANSFER-1' } },
  {
    name: 'stored id ready, refreshed after expiry',
    provider: 'premiumize',
    stored: { id: 'TEST-TRANSFER-1' },
    refresh: true,
    uses: [u('premiumize-status-finished'), u('premiumize-files')],
    expect: { descriptor: true, storedAfter: 'TEST-TRANSFER-1' },
  },
  { name: 'running', provider: 'premiumize', stored: { id: 'TEST-TRANSFER-1' }, uses: [u('premiumize-status-running')], expect: { code: 'rate-limited', retry: 30, message: /40%/ } },
  { name: 'finished but still copying', provider: 'premiumize', stored: { id: 'TEST-TRANSFER-1' }, uses: [u('premiumize-status-copying')], expect: { code: 'rate-limited', retry: 30 } },
  { name: 'queued', provider: 'premiumize', stored: { id: 'TEST-TRANSFER-1' }, uses: [u('premiumize-status-queued')], expect: { code: 'rate-limited', retry: 30 } },
  { name: 'failed', provider: 'premiumize', stored: { id: 'TEST-TRANSFER-1' }, uses: [u('premiumize-status-error')], expect: { code: 'network', message: /Premiumize could not fetch this recording/, storedAfter: null } },
  {
    name: 'stalled at 0% for 10 minutes',
    provider: 'premiumize',
    stored: { id: 'TEST-TRANSFER-1', ageMs: STALE },
    uses: [u('premiumize-status-running', premiumizeTransfers((t) => t.map((x) => ({ ...x, progress: 0 }))), 'progress 0')],
    expect: { code: 'network', storedAfter: null },
  },
  { name: 'missing id, found again in the account', provider: 'premiumize', stored: { id: 'TEST-TRANSFER-OLD' }, uses: [u('premiumize-status-running')], expect: { code: 'rate-limited', storedAfter: 'TEST-TRANSFER-1' } },
  { name: 'missing file', provider: 'premiumize', stored: { id: 'TEST-TRANSFER-1' }, archive: 'missing-file', uses: [u('premiumize-status-finished'), u('premiumize-files')], expect: { code: 'not-entitled', message: /lacks the file/ } },
  { name: 'size mismatch', provider: 'premiumize', stored: { id: 'TEST-TRANSFER-1' }, archive: 'size-mismatch', uses: [u('premiumize-status-finished'), u('premiumize-files')], expect: { code: 'network', message: /does not match archive\.org/ } },
  {
    name: 'unlisted link host',
    provider: 'premiumize',
    stored: { id: 'TEST-TRANSFER-1' },
    uses: [u('premiumize-status-finished', premiumizeFolder('TEST-FOLDER-2'), 'the folder with unlisted links'), u('premiumize-files-unlisted-host')],
    expect: { descriptor: true, warns: 0 },
  },
  // The link may name any server now, so a link that carries the key in any form must not leave the plugin.
  {
    name: 'link that carries the key',
    provider: 'premiumize',
    stored: { id: 'TEST-TRANSFER-1' },
    uses: [u('premiumize-status-finished'), u('premiumize-files', premiumizeLinksWith((key) => encodeURIComponent(key)), 'links with the key')],
    expect: { code: 'network', message: /PluginError: Premiumize returned a link that carries the key$/ },
  },
  {
    name: 'link that carries the key in base64',
    provider: 'premiumize',
    stored: { id: 'TEST-TRANSFER-1' },
    uses: [u('premiumize-status-finished'), u('premiumize-files', premiumizeLinksWith((key) => Buffer.from(key).toString('base64')), 'links with the key in base64')],
    expect: { code: 'network', message: /PluginError: Premiumize returned a link that carries the key$/ },
  },
  { name: 'bad key', provider: 'premiumize', uses: [u('premiumize-account-bad-key', retarget(`${PM}/transfer/list`), 'the authentication_failed answer on the first call')], expect: { code: 'auth-required' } },
  { name: 'quota (account limit)', provider: 'premiumize', uses: [emptyList, u('premiumize-cache-miss'), u('premiumize-add-quota')], expect: { code: 'not-entitled', message: /account limit/ } },
  { name: 'rate limit', provider: 'premiumize', uses: [emptyList, u('premiumize-cache-miss'), u('premiumize-add-rate-limited')], expect: { code: 'rate-limited', retry: 30 } },
  {
    name: '5xx',
    provider: 'premiumize',
    stored: { id: 'TEST-TRANSFER-1' },
    uses: [u('premiumize-status-finished', premiumizeFolder('TEST-FOLDER-5XX'), 'the folder whose list fails'), u('premiumize-server-error')],
    expect: { code: 'network' },
  },
  { name: 'wrong-shaped answer', provider: 'premiumize', uses: [u('premiumize-status-running', premiumizeTransfers(() => 'x'), 'transfers is not a list')], expect: { code: 'network' } },
  { name: 'offline', provider: 'premiumize', uses: [], failures: [`${PM}/transfer/list`], expect: { code: 'network', reason: 'offline' } },
  {
    name: 'request cap overrun',
    provider: 'premiumize',
    uses: [emptyList, u('premiumize-cache-miss'), u('premiumize-add', premiumizeAddId('TEST-TRANSFER-GONE'), 'the add answers an id the list never shows')],
    expect: { code: 'network', message: /more than 8/ },
  },
  { name: 'archive has no torrent', provider: 'premiumize', torrent: 'missing', uses: [], expect: { code: 'not-entitled' } },
  { name: 'only the other key set', provider: 'premiumize', settings: 'other-key', uses: [], expect: { code: 'auth-required' } },
  { name: 'route direct with the key set', provider: 'premiumize', settings: 'direct', uses: [], expect: { descriptor: true } },
];

const FLOWS: Flow[] = [...TORBOX, ...PREMIUMIZE];
/** Account answers: the plugin never asks for them. They are loaded in every flow, must never be requested, and their
 *  values are scanned for like every other answer's. */
const NEVER_REQUESTED = ['torbox-account', 'premiumize-account'];

// ------------------------------------------------------------------------------------------------ the scanner

interface Needle {
  kind: string;
  value: string;
  /** Numbers match only as a whole number. */
  whole?: boolean;
}
interface Sink {
  where: string;
  text: string;
}

/** Every spelling of a key that must not appear: as typed, percent-encoded (both cases), form-encoded, base64(url), hex. */
function keyForms(key: string): Needle[] {
  const bytes = Buffer.from(key, 'utf8');
  const pct = encodeURIComponent(key);
  const b64 = bytes.toString('base64');
  const forms: Array<[string, string]> = [
    ['key as typed', key],
    ['key percent-encoded', pct],
    ['key percent-encoded (lower case)', pct.replace(/%[0-9A-F]{2}/g, (m) => m.toLowerCase())],
    ['key form-encoded', new URLSearchParams({ k: key }).toString().slice(2)],
    ['key form-encoded', pct.replace(/%20/g, '+')],
    ['key JSON-escaped', inner(key)],
    ['key base64', b64],
    ['key base64', b64.replace(/=+$/, '')],
    ['key base64url', bytes.toString('base64url')],
    ['key hex', bytes.toString('hex')],
    ['key hex', bytes.toString('hex').toUpperCase()],
  ];
  return forms.map(([kind, value]) => ({ kind, value }));
}

const ID_FIELDS = new Set(['id', 'torrent_id', 'folder_id', 'file_id', 'parent_id', 'other_cloud_id', 'file_ids']);
const ACCOUNT_FIELDS = new Set(['plan', 'is_subscribed', 'premium_expires_at', 'premium_until', 'limit_used', 'space_used', 'customer_id', 'email', 'auth_id', 'user_id']);
const TEXT_FIELDS = new Set(['detail', 'message']);

/** The secrets a set of answers holds: links, ids, account details, answer texts and request URLs. */
function needlesOf(docs: readonly Doc[]): Needle[] {
  const out: Needle[] = [];
  const add = (kind: string, value: unknown) => {
    if (typeof value === 'number' && Number.isFinite(value) && String(value).replace(/\D/g, '').length >= 4) out.push({ kind, value: String(value), whole: true });
    if (typeof value === 'string' && value.length >= 4) out.push({ kind, value });
  };
  const walk = (value: unknown, name?: string) => {
    if (Array.isArray(value)) {
      for (const x of value) {
        if (name === 'file_ids') add('provider id', x);
        else walk(x, name);
      }
      return;
    }
    if (isRecord(value)) {
      for (const [k, x] of Object.entries(value)) {
        if (ID_FIELDS.has(k) && !Array.isArray(x)) add('provider id', x);
        if (ACCOUNT_FIELDS.has(k)) {
          if (k !== 'plan') out.push({ kind: 'account detail', value: k });
          add('account detail', x);
        }
        if (TEXT_FIELDS.has(k) && typeof x === 'string' && x.length >= 6) out.push({ kind: 'answer text', value: x });
        walk(x, k);
      }
      return;
    }
    if (typeof value === 'string' && value.startsWith('https://')) out.push(...linkNeedles(value));
  };
  for (const doc of docs) {
    for (const f of doc.fixtures) {
      out.push(...requestNeedles(String(f.request['url'])));
      walk(f.request['body']);
      walk(f.response?.['body']);
    }
  }
  return out;
}

function linkNeedles(link: string): Needle[] {
  const url = new URL(link);
  const out: Needle[] = [
    { kind: 'download link', value: link },
    { kind: 'download link', value: link.slice('https://'.length) },
    { kind: 'download link', value: url.pathname + url.search },
    // Without its query (the token) a link is still a link.
    { kind: 'download link', value: url.host + url.pathname },
    { kind: 'download link', value: url.pathname },
  ];
  if (url.search !== '') out.push({ kind: 'download link query', value: url.search.slice(1) });
  return out;
}

function requestNeedles(requestUrl: string): Needle[] {
  const url = new URL(requestUrl);
  const out: Needle[] = [
    { kind: 'request URL', value: requestUrl },
    { kind: 'request URL', value: requestUrl.slice('https://'.length) },
    { kind: 'request URL', value: url.pathname + url.search },
    { kind: 'request URL', value: url.host + url.pathname },
    { kind: 'request URL', value: url.pathname },
  ];
  if (url.search !== '') out.push({ kind: 'request URL query', value: url.search.slice(1) });
  return out;
}

const EMAIL = /[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}/;

function hits(text: string, n: Needle): boolean {
  if (!n.whole) return text.includes(n.value);
  return new RegExp(`(?<![0-9])${n.value.replace(/\./g, '\\.')}(?![0-9])`).test(text);
}

/** Every (kind, place) where a needle or an e-mail-like value appears. */
function scan(sinks: readonly Sink[], needles: readonly Needle[]): string[] {
  const found = new Set<string>();
  for (const sink of sinks) {
    for (const n of needles) if (hits(sink.text, n)) found.add(`${n.kind} in ${sink.where}`);
    if (EMAIL.test(sink.text)) found.add(`account detail (e-mail) in ${sink.where}`);
  }
  return [...found].sort();
}

interface StorageWrite {
  member: string;
  key: string;
  value?: unknown;
}

/**
 * The storage rules: only the response cache of the catalogue (`lv1.*`, librivox.org and archive.org answers) and
 * `debrid.<provider>.<identifier>` holding exactly `{ id, at }`. Everything written is scanned, except the stored id
 * itself in its one allowed place. Returns the storage sinks to scan and the structural findings.
 */
function storageSinks(writes: readonly StorageWrite[], provider: Provider): { sinks: Sink[]; findings: string[] } {
  const sinks: Sink[] = [];
  const findings: string[] = [];
  const debridKey = `debrid.${provider}.${ITEM}`;
  for (const [i, w] of writes.entries()) {
    const where = `storage ${w.member} #${i}`;
    if (w.key === debridKey) {
      if (w.member === 'storage.set') {
        const v = w.value;
        // Tasks 7.7 and 7.8 add the one number `reached` (when the provider last showed a sign of its fetch); nothing else may join `{ id, at }`.
        const ok = isRecord(v) && ['at,id', 'at,id,reached'].includes(Object.keys(v).sort().join(',')) && (v['reached'] === undefined || typeof v['reached'] === 'number') && typeof v['id'] === 'string' && v['id'] !== '' && typeof v['at'] === 'number';
        if (!ok) findings.push(`stored value under ${debridKey} is not exactly { id, at } or { id, at, reached }: ${JSON.stringify(Object.keys(isRecord(v) ? v : {}))}`);
        sinks.push({ where: `${where} key`, text: w.key }, { where: `${where} value.at`, text: JSON.stringify(isRecord(v) ? v['at'] : v) });
        if (!ok) sinks.push({ where: `${where} value`, text: JSON.stringify(v) });
      } else sinks.push({ where: `${where} key`, text: w.key });
      continue;
    }
    if (w.key.startsWith('debrid.')) findings.push(`unexpected debrid storage key ${w.key}`);
    else if (w.key === 'lv1.cache-index') {
      // The index lists cache keys only.
    } else if (w.key.startsWith('lv1.c.')) {
      const url = w.key.slice('lv1.c.'.length);
      if (!url.startsWith('https://librivox.org/') && !url.startsWith('https://archive.org/') && !/^h\d+\./.test(url)) findings.push(`a cache entry for a URL that is not the catalogue's: ${w.key}`);
    } else findings.push(`unexpected storage key ${w.key}`);
    // Catalogue URLs (feed, metadata) are public: the cache keys entries by them. They are removed from the text so
    // that the request-URL needles of the catalogue do not match; provider URLs, links and the rest still do.
    const strip = (t: string) => t.split(FEED_URL).join('<feed>').split(META_URL).join('<metadata>');
    sinks.push({ where: `${where} key`, text: strip(w.key) }, { where: `${where} value`, text: strip(JSON.stringify(w.value ?? null)) });
  }
  return { sinks, findings };
}

interface Request {
  url: string;
  headers: Record<string, string>;
  body: unknown;
}

const bodyText = (body: unknown): string => {
  if (typeof body === 'string') return body;
  if (isRecord(body) && typeof body['base64'] === 'string') return `${body['base64']}\n${Buffer.from(body['base64'], 'base64').toString('latin1')}`;
  return JSON.stringify(body ?? null);
};

/** Where the key went: only to the provider's API host, in the way design D7 says. */
function destinationFindings(requests: readonly Request[], key: string, provider: Provider): string[] {
  const out: string[] = [];
  const forms = keyForms(key).map((n) => n.value);
  for (const r of requests) {
    const host = new URL(r.url).host;
    const auth = Object.entries(r.headers).find(([n]) => n.toLowerCase() === 'authorization')?.[1];
    const text = [r.url, ...Object.entries(r.headers).map(([n, v]) => `${n}: ${v}`), bodyText(r.body)].join('\n');
    const carries = auth !== undefined || forms.some((f) => text.includes(f));
    if (carries && host !== API_HOST[provider]) out.push(`the key went to ${host}`);
    if (/(^|\.)(archive\.org|librivox\.org|tb-cdn\.st|energycdn\.com)$/.test(host) && carries) out.push(`the key went to a non-provider host ${host}`);
    if (host !== API_HOST[provider]) continue;
    const query = new URL(r.url).searchParams;
    if (provider === 'torbox' && r.url.startsWith(`${TB}/requestdl`)) {
      if (query.get('token') !== key) out.push('requestdl does not carry the key as its token');
      if (query.get('redirect') !== 'false') out.push('requestdl without redirect=false');
      if (auth !== undefined) out.push('requestdl also sent an Authorization header');
    } else {
      if (auth !== `Bearer ${key}`) out.push(`${r.url.split('?')[0]} has no Bearer key`);
      if (forms.some((f) => r.url.includes(f))) out.push(`the key is in the URL of ${host}${new URL(r.url).pathname}`);
    }
  }
  return out;
}

// ------------------------------------------------------------------------------------------------ running a flow

let realBundle = '';
let leakyBundle = '';
beforeAll(async () => {
  const real = await bundlePlugin({ projectDir: DIR, entry: join(DIR, 'src/index.ts') });
  expect(real.problems).toEqual([]);
  realBundle = real.code ?? '';
  const leaky = await bundlePlugin({ projectDir: DIR, entry: join(DIR, 'test/support/leaky-entry.ts') });
  expect(leaky.problems).toEqual([]);
  leakyBundle = leaky.code ?? '';
});

const open: HarnessEngine[] = [];
afterEach(async () => {
  for (const engine of open.splice(0)) await engine.dispose();
});

/** Fixture files whose answers some flow used (by file name), over the whole run. */
const consumed = new Set<string>();
const loaded = new Set<string>();
let flowsRun = 0;

const withoutUrl = (file: Json): Json => {
  const rest = { ...file };
  delete rest['url'];
  return rest;
};

interface Outcome {
  descriptors: Json[];
  faults: PluginFault[];
  findings: string[];
  warns: number;
  logs: Array<{ level?: string; message?: string; fields?: Json }>;
  host: MockHost;
  requests: Request[];
}

async function runFlow(flow: Flow, key: string, options: { leak?: string } = {}): Promise<Outcome> {
  const docs = [...flow.uses.map((x) => ({ file: x.file, doc: debridDoc(x.file, key, x.edit) })), ...NEVER_REQUESTED.map((file) => ({ file, doc: debridDoc(file, key) }))];
  const failures = inlineDoc((flow.failures ?? []).map((url) => ({ request: { method: 'GET', url }, failure: { reason: 'offline' } })));
  const fixtures: Fixture[] = [
    ...parseFixtureFile(JSON.stringify(archiveDoc(flow.archive ?? 'normal', flow.torrent ?? 'ok')), 'archive'),
    ...parseFixtureFile(JSON.stringify(failures), 'failures'),
    ...docs.flatMap(({ file, doc }) => parseFixtureFile(JSON.stringify(doc), file)),
  ];
  for (const { file } of docs) loaded.add(file);

  const settings: Record<string, unknown> =
    flow.settings === 'direct'
      ? { downloadRoute: 'direct', [KEY_SETTING[flow.provider]]: key }
      : flow.settings === 'other-key'
        ? { downloadRoute: flow.provider, [KEY_SETTING[flow.provider === 'torbox' ? 'premiumize' : 'torbox']]: key }
        : { downloadRoute: flow.provider, [KEY_SETTING[flow.provider]]: key };
  const clock = new MockClock();
  const kept: unknown[] = [];
  const host = new MockHost({ manifest: MANIFEST, clock, fixtures, settings, onLog: (e) => kept.push(e) });
  if (flow.stored) await host.storage.set(`debrid.${flow.provider}.${ITEM}`, { id: flow.stored.id, at: clock.now() - (flow.stored.ageMs ?? 0) });
  if (options.leak) await host.storage.set('test.leak', options.leak);
  // The log as the plugin wrote it, before the host's redaction, and as the host kept it.
  const raw: HarnessLogEntry[] = [];
  const engine = await HarnessEngine.load(options.leak ? leakyBundle : realBundle, {
    entryPoints: ENTRY_POINTS,
    ...host.engineOptions(),
    onLog: (e) => {
      raw.push(e);
      host.log.onLog(e);
    },
  });
  open.push(engine);

  const descriptors: Json[] = [];
  const faults: PluginFault[] = [];
  for (let call = 0; call < (flow.refresh ? 2 : 1); call += 1) {
    if (call > 0) clock.advance(51 * 60 * 1000);
    try {
      descriptors.push((await engine.call('getDownload', [RECORDING])) as Json);
    } catch (e) {
      if (!(e instanceof PluginFault)) throw e;
      faults.push(e);
    }
  }

  const uses = (host.fetch as unknown as { uses: Map<Fixture, number> }).uses;
  for (const [fixture, count] of uses) if (count > 0) consumed.add((fixture as unknown as { source: string }).source);

  const requests: Request[] = host.calls
    .filter((c) => c.member === 'fetch')
    .map((c) => {
      const o = (c.args[1] ?? {}) as { headers?: Record<string, string>; body?: unknown };
      return { url: String(c.args[0]), headers: o.headers ?? {}, body: o.body };
    });
  const writes: StorageWrite[] = host.calls
    .filter((c) => c.member === 'storage.set' || c.member === 'storage.remove')
    .map((c) => ({ member: c.member, key: String(c.args[0]), value: c.args[1] }));

  // Secrets of this flow: the key, everything in every recorded answer, and every request the plugin made.
  const allDocs = [...readdirSync(DEBRID).filter((f) => f.endsWith('.json')).map((f) => debridDoc(f.replace(/\.json$/, ''), key)), ...docs.map((d) => d.doc)];
  const needles = [...keyForms(key), ...needlesOf(allDocs), ...requests.flatMap((r) => requestNeedles(r.url))];
  if (flow.stored) needles.push({ kind: 'provider id', value: flow.stored.id });
  const catalogue = new Set([FEED_URL, META_URL]);
  const storageNeedles = needles.filter((n) => !(n.kind.startsWith('request URL') && [...catalogue].some((c) => requestNeedles(c).some((x) => x.value === n.value))));

  const sinks: Sink[] = [
    ...raw.map((e, i) => ({ where: `log (as written) #${i}`, text: JSON.stringify(e.args) })),
    ...kept.map((e, i) => ({ where: `log (as kept) #${i}`, text: JSON.stringify(e) })),
    ...faults.flatMap((f, i) => [
      { where: `error #${i} message`, text: f.message },
      { where: `error #${i} detail`, text: f.detail },
      { where: `error #${i} thrown record`, text: JSON.stringify(f.thrown ?? null) },
      { where: `error #${i} String()`, text: String(f) },
      { where: `error #${i} stack`, text: f.stack ?? '' },
    ]),
    ...descriptors.map((d, i) => ({ where: `descriptor #${i} (without URLs)`, text: JSON.stringify({ ...d, files: (d['files'] as Json[]).map(withoutUrl) }) })),
  ];
  const storage = storageSinks(writes, flow.provider);
  const findings = [...scan(sinks, needles), ...scan(storage.sinks, storageNeedles), ...storage.findings, ...destinationFindings(requests, key, flow.provider)];

  // Fixtures must answer every request (an unanswered one would end the flow early), and none is an account call.
  host.assertNoUnmatched();
  for (const r of requests) expect(r.url).not.toMatch(/\/user\/me|\/account\/info/);
  flowsRun += options.leak ? 0 : 1;
  const warns = kept.filter((e) => (e as { level?: string }).level === 'warn').length;
  return { descriptors, faults, findings, warns, logs: kept as Outcome['logs'], host, requests };
}

// ------------------------------------------------------------------------------------------------ the flows

describe.each(KEYS)('every flow leaks nothing (key %j)', (key) => {
  it.each(FLOWS.map((f) => [`${f.provider}: ${f.name}`, f] as const))('%s', async (_name, flow) => {
    const r = await runFlow(flow, key);
    // The flow reached the branch it is named for.
    const e = flow.expect;
    if (e.descriptor) {
      expect(r.faults.map((f) => f.message)).toEqual([]);
      expect(r.descriptors.length).toBe(flow.refresh ? 2 : 1);
      for (const d of r.descriptors) {
        expect((d['files'] as Json[]).map((f) => f['sizeBytes'])).toEqual(FILES.map((f) => f.size));
        for (const f of d['files'] as Json[]) expect(f['headers']).toBeUndefined();
      }
    } else {
      expect(r.descriptors).toEqual([]);
      const thrown = r.faults[0]?.thrown;
      expect(thrown?.code, r.faults[0]?.message).toBe(e.code);
      if (e.retry !== undefined) expect(thrown?.retryAfterSeconds).toBe(e.retry);
      if (e.message) expect(r.faults[0]?.message).toMatch(e.message);
      if (e.reason) expect(thrown?.reason).toBe(e.reason);
    }
    if (e.storedAfter !== undefined) {
      const stored = await r.host.storage.get(`debrid.${flow.provider}.${ITEM}`);
      expect(e.storedAfter === null ? stored : (stored as Json | null)?.['id']).toEqual(e.storedAfter);
    }
    if (e.warns !== undefined) expect(r.warns).toBe(e.warns);
    if (flow.settings !== undefined) expect(r.requests.filter((x) => new URL(x.url).host === API_HOST[flow.provider])).toEqual([]);
    expect(r.findings).toEqual([]);
  });
});

// ------------------------------------------------------------------------------------------------ the detail lines (DBR-604)

/** The detail line each failure path writes before its error, as fields (every one also passes the scans above). */
const DETAIL: Array<[provider: Provider, flow: string, message: RegExp, fields: Json]> = [
  ['torbox', 'failed', /TorBox could not fetch/, { state: 'failed' }],
  ['torbox', 'stalled at 0% for 10 minutes', /did not start this recording in time/, { state: 'stalled', percent: 0, waitedMinutes: 11 }],
  ['torbox', 'missing file', /lacks a chosen file/, { offered: 3, singleArchive: false, extensions: ['mp3'], chosen: 3 }],
  ['torbox', 'size mismatch', /differs in size/, { expectedBytes: 2097153, actualBytes: 2097152 }],
  ['torbox', 'bad key', /answered with an error/, { status: 401 }],
  ['torbox', 'quota (slots full)', /answered with an error/, { status: 429, code: 'ACTIVE_LIMIT' }],
  ['torbox', '5xx', /answered with an error/, { status: 503 }],
  ['torbox', 'archive has no torrent', /did not give the torrent/, { status: 404 }],
  ['torbox', 'archive torrent unreadable', /torrent is not readable/, { status: 200 }],
  ['torbox', 'request cap overrun', /request cap/, { requests: 8 }],
  ['premiumize', 'failed', /Premiumize could not fetch/, { state: 'failed', providerState: 'error' }],
  ['premiumize', 'stalled at 0% for 10 minutes', /did not start this recording in time/, { state: 'stalled', percent: 0, providerState: 'running' }],
  ['premiumize', 'missing file', /lacks a chosen file/, { offered: 3, singleArchive: false, extensions: ['mp3'] }],
  ['premiumize', 'size mismatch', /differs in size/, { expectedBytes: 2097153, actualBytes: 2097152 }],
  ['premiumize', 'bad key', /answered with an error/, { status: 200, code: 'authentication_failed' }],
  ['premiumize', 'quota (account limit)', /answered with an error/, { code: 'account_limit_reached' }],
];

describe.each(KEYS)('every failure path writes its detail line, and only secrets-free fields (key %j)', (key) => {
  it.each(DETAIL.map((d) => [`${d[0]}: ${d[1]}`, d] as const))('%s', async (_name, [provider, name, message, fields]) => {
    const flow = FLOWS.find((f) => f.provider === provider && f.name === name);
    expect(flow, `no flow named ${name}`).toBeDefined();
    const r = await runFlow(flow as Flow, key);
    flowsRun -= 1; // a second run of a flow in the table above is not a new flow
    expect(r.findings).toEqual([]);
    const lines = r.logs.filter((l) => l.level === 'warn' && message.test(String(l.message)));
    expect(lines, JSON.stringify(r.logs)).toHaveLength(1);
    expect(lines[0]?.fields).toMatchObject({ provider, ...fields });
    // No URL, query, token, header, key form, e-mail or id shape in any line of the call.
    for (const entry of r.logs) {
      const text = JSON.stringify(entry);
      expect(text).not.toMatch(/https?:|:\/\/|token=|authorization|bearer/i);
      expect(text).not.toMatch(EMAIL);
      for (const n of keyForms(key)) expect(text.includes(n.value)).toBe(false);
    }
  });
});

// ------------------------------------------------------------------------------------------------ negative controls

describe('the scanner catches each kind of leak', () => {
  const key = ODD_KEY;
  const needles = () => [...keyForms(key), ...needlesOf(readdirSync(DEBRID).filter((f) => f.endsWith('.json')).map((f) => debridDoc(f.replace(/\.json$/, ''), key)))];

  it('the second key really changes under every encoding', () => {
    const values = keyForms(key).map((n) => n.value);
    expect(new Set(values).size).toBeGreaterThanOrEqual(8);
    expect(encodeURIComponent(key)).not.toBe(key);
    expect(new URLSearchParams({ k: key }).toString().slice(2)).not.toBe(encodeURIComponent(key));
  });

  it.each(keyForms(ODD_KEY).map((n) => [n.kind, n.value] as const))('%s (%s)', (kind, value) => {
    expect(scan([{ where: 'log', text: `x ${value} y` }], needles())).toContain(`${kind} in log`);
  });

  it.each([
    ['download link', 'https://nexus-1.weur.tb-cdn.st/dl/fixture/beacon_test_librivox_02_64kb.mp3'],
    ['download link', '/cdn3sto/fixture/1900000000/0/beacon_test_librivox_01_64kb.mp3'],
    ['download link query', `token=${encodeURIComponent(ODD_KEY)}`],
    ['request URL', 'https://www.premiumize.me/api/folder/list?id=TEST-FOLDER-1'],
    ['request URL', '/v1/api/torrents/requestdl/batch'],
    ['provider id', 'transfer TEST-TRANSFER-1'],
    ['provider id', 'torrent 4203 failed'],
    ['provider id', 'file 880002'],
    ['provider id', 'folder TEST-FOLDER-2'],
    ['account detail', 'until 4070908800'],
    ['account detail', 'premium_until'],
    ['account detail', 'space 1234567'],
    ['answer text', 'You have reached the limit of active torrents for your plan.'],
    ['answer text', 'File 2 of 3 uploaded'],
    ['account detail (e-mail)', 'a@b.example'],
  ])('%s: %s', (kind, text) => {
    expect(scan([{ where: 'error', text }], needles()).some((f) => f.startsWith(kind))).toBe(true);
  });

  it('does not match an id inside a longer number', () => {
    expect(scan([{ where: 'x', text: 'at 1742030000' }], [{ kind: 'provider id', value: '4203', whole: true }])).toEqual([]);
  });

  it('a stored value with more than { id, at }, a transfer id stored elsewhere, and an unknown key are caught', () => {
    const bad = storageSinks(
      [
        { member: 'storage.set', key: `debrid.torbox.${ITEM}`, value: { id: '4203', at: 1, link: 'x' } },
        { member: 'storage.set', key: 'lastTransfer', value: '4203' },
        { member: 'storage.set', key: 'lv1.c.https://api.torbox.app/v1/api/torrents/mylist', value: {} },
      ],
      'torbox',
    );
    expect(bad.findings.join('\n')).toMatch(/not exactly \{ id, at \}/);
    expect(bad.findings.join('\n')).toMatch(/unexpected storage key lastTransfer/);
    expect(bad.findings.join('\n')).toMatch(/not the catalogue's/);
    expect(scan(bad.sinks, needles()).join('\n')).toMatch(/provider id in storage storage.set #1 value/);
    const good = storageSinks([{ member: 'storage.set', key: `debrid.torbox.${ITEM}`, value: { id: '4203', at: 1 } }], 'torbox');
    expect(good.findings).toEqual([]);
    expect(scan(good.sinks, needles())).toEqual([]);
  });

  it('a descriptor field that is not a URL is scanned', () => {
    expect(scan([{ where: 'descriptor', text: JSON.stringify({ files: [{ sizeBytes: 1, mimeType: `audio/mpeg; ${key}` }] }) }], needles())).toContain('key as typed in descriptor');
  });

  it.each([
    ['an Authorization header to archive.org', { url: TORRENT_URL, headers: { authorization: `Bearer ${ODD_KEY}` }, body: undefined }, /archive\.org/],
    ['a key in a custom header to a CDN', { url: 'https://0-cdn2-ovh-fra.energycdn.com/x', headers: { 'x-k': ODD_KEY }, body: undefined }, /energycdn\.com/],
    ['a base64 key in a body to librivox.org', { url: 'https://librivox.org/x', headers: {}, body: { base64: Buffer.from(`k=${ODD_KEY}`).toString('base64') } }, /librivox\.org/],
    ['a token to a TorBox CDN host', { url: `https://nexus-1.weur.tb-cdn.st/dl/x?token=${encodeURIComponent(ODD_KEY)}`, headers: {}, body: undefined }, /tb-cdn\.st/],
    ['the Premiumize key in a URL', { url: `${PM}/transfer/list?apikey=${encodeURIComponent(ODD_KEY)}`, headers: { authorization: `Bearer ${ODD_KEY}` }, body: undefined }, /in the URL/],
  ])('destinations: %s', (_name, request, pattern) => {
    const provider: Provider = request.url.startsWith(PM) ? 'premiumize' : 'torbox';
    expect(destinationFindings([request as Request], ODD_KEY, provider).join('\n')).toMatch(pattern);
  });

  it('destinations: requestdl without the token, or with a Bearer header, is caught', () => {
    expect(destinationFindings([{ url: `${TB}/requestdl/batch?torrent_id=1&redirect=false`, headers: { authorization: `Bearer ${ODD_KEY}` }, body: '' }], ODD_KEY, 'torbox').join('\n')).toMatch(
      /does not carry the key[\s\S]*Authorization/,
    );
  });
});

describe('a leaking provider is caught through the real capture', () => {
  const stored = TORBOX.find((f) => f.name === 'stored id ready') as Flow;
  it.each([
    ['log-key', /key as typed in log \(as written\)/],
    ['log-data-encoded-key', /key percent-encoded in log/],
    ['storage-key-hex-key', /unexpected storage key k\.|key hex in storage/],
    ['storage-value-link', /download link in storage/],
    ['log-link-query', /download link query in log/],
    ['log-request-url', /request URL in log/],
    ['error-provider-id', /provider id in error #0 message/],
    ['storage-id-elsewhere', /provider id in storage/],
    ['log-account', /account detail \(e-mail\) in log/],
    ['error-account-detail', /answer text in error #0/],
    ['send-key-to-archive', /the key went to archive\.org/],
  ])('%s', async (mode, pattern) => {
    for (const key of KEYS) {
      const r = await runFlow(stored, key, { leak: mode });
      expect(r.findings.join('\n'), `${mode} with ${key}`).toMatch(pattern);
    }
  });

  it('error-base64-key: the route now replaces a message that holds the key in another form (DBR-408), so nothing leaks', async () => {
    for (const key of KEYS) {
      const r = await runFlow(stored, key, { leak: 'error-base64-key' });
      expect(r.findings, `with ${key}`).toEqual([]);
    }
  });

  it('the same flow without a leak is clean (the control of the controls)', async () => {
    const r = await runFlow(stored, ODD_KEY, { leak: 'none' });
    expect(r.findings).toEqual([]);
    expect(r.descriptors).toHaveLength(1);
  });
});

// ------------------------------------------------------------------------------------------------ the guard

describe('every recorded answer is scanned', () => {
  it('no fixture file exists that no flow consumes', () => {
    const files = readdirSync(DEBRID)
      .filter((f) => f.endsWith('.json'))
      .map((f) => f.replace(/\.json$/, ''))
      .sort();
    const named = new Set([...FLOWS.flatMap((f) => f.uses.map((x) => x.file)), ...NEVER_REQUESTED]);
    expect(files.filter((f) => !named.has(f))).toEqual([]);
    expect([...named].filter((f) => !files.includes(f))).toEqual([]);
    // The flows above ran (in this file, before this test) and answered from each file at least once.
    expect(flowsRun).toBe(FLOWS.length * KEYS.length);
    expect(files.filter((f) => !NEVER_REQUESTED.includes(f) && !consumed.has(f))).toEqual([]);
    expect(NEVER_REQUESTED.filter((f) => consumed.has(f) || !loaded.has(f))).toEqual([]);
  });
});
