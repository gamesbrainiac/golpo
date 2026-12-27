import { Given, When, Then } from '@cucumber/cucumber';
import { spawnSync } from 'node:child_process';
import { cpSync, mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { ENTRY_POINTS, PLUGIN_DIR, hostAllowed, lv } from '../support/librivox.js';

// Steps of the @plugin-librivox-debrid scenarios (task DBR-401). Every step here is a stub that
// fails with "pending (<task>)": the implementing tasks of add-librivox-debrid (DBR-402 to DBR-408)
// replace the stub of each step they need with a real one that drives the LibriVox plugin through
// the plugin SDK harness, and remove the @wip tags of their scenarios. The Given "the LibriVox
// plugin is loaded on the harness" is shared with the LibriVox plugin's own steps. Cucumber
// matches a step by its text whatever its keyword, so each text is registered once.

const pending = (task, what) => {
  throw new Error(`pending (${task}): ${what}`);
};
const stub = (task, text) => {
  const pattern = new RegExp(`^${text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}$`);
  Given(pattern, () => pending(task, text));
};

// ---------------------------------------------------------------- offline provider tests (DBR-408)
// The plugin's own vitest files for both providers and the no-secrets scan run in a child process with the REF-117 guard
// (support/no-network.cjs) preloaded: it refuses every TCP, DNS, HTTP and fetch attempt and logs each one. A control
// first proves the guard is live in a child of this kind, so an empty log means "no attempt", not "no guard".
const GUARD = join(dirname(fileURLToPath(import.meta.url)), '../support/no-network.cjs');
const PROVIDER_TESTS = ['test/torbox.test.ts', 'test/premiumize.test.ts', 'test/no-secrets.test.ts'];

When(/^the plugin's tests run the TorBox and Premiumize flows on the fixtures$/, { timeout: 240_000 }, function () {
  const log = join(mkdtempSync(join(tmpdir(), 'debrid-offline-')), 'attempts.log');
  // No colour: CI forces it on, and escape codes inside the summary lines would defeat the checks below.
  const env = { ...process.env, GOLPO_NO_NETWORK_LOG: log, NODE_OPTIONS: `--require ${GUARD}`, NO_COLOR: '1', FORCE_COLOR: '0' };
  writeFileSync(log, '');
  const control = spawnSync(process.execPath, ['-e', "fetch('https://example.invalid/').catch(() => {})"], { env, encoding: 'utf8' });
  assert.equal(control.status, 0, control.stderr);
  assert.match(readFileSync(log, 'utf8'), /fetch https:\/\/example\.invalid/, 'the offline guard did not record the control attempt');
  writeFileSync(log, '');
  const run = spawnSync('npx', ['vitest', 'run', ...PROVIDER_TESTS], { cwd: PLUGIN_DIR, env, encoding: 'utf8', timeout: 220_000 });
  const output = `${run.stdout}\n${run.stderr}`.replace(/\u001b\[[0-9;]*[A-Za-z]/g, '');
  this.offlineRun = { status: run.status, output, attempts: readFileSync(log, 'utf8').trim() };
});

Then(/^they pass with no network access$/, function () {
  const { status, output, attempts } = this.offlineRun;
  assert.equal(status, 0, output);
  assert.match(output, /Test Files\s+3 passed \(3\)/, output);
  // Only the summary lines count: a slow test's title is printed too, and flows are named "failed" or "stalled".
  const summary = output.split('\n').filter((line) => /^\s*(Test Files|Tests)\s/.test(line));
  assert.equal(summary.length, 2, output);
  for (const line of summary) assert.doesNotMatch(line, /failed|skipped|todo/, output);
  assert.match(output, /Tests\s+\d+ passed \(\d+\)/, output);
  assert.equal(attempts, '', `a network attempt was made:\n${attempts}`);
});

// ---------------------------------------------------------------- recorded fixtures (DBR-402)
// The scrub rules live in the plugin's test/support/fixture-scrub.mjs, shared with its vitest file.

const scrub = () => import(join(PLUGIN_DIR, 'test/support/fixture-scrub.mjs'));
const FIXTURES = () => join(PLUGIN_DIR, 'fixtures', 'debrid');

When(/^a fixture file contains a TorBox download link with a real-looking token$/, async function () {
  // A temp copy of the debrid fixtures plus one planted file; the committed fixtures stay clean.
  const dir = mkdtempSync(join(tmpdir(), 'debrid-fixtures-'));
  cpSync(FIXTURES(), dir, { recursive: true });
  const planted = 'abcdefghijklmnopqrstuvwxyz0123456789';
  writeFileSync(
    join(dir, 'planted-link.json'),
    JSON.stringify({ format: 1, fixtures: [{ request: { method: 'GET', url: 'https://api.torbox.app/v1/api/user/me' }, response: { status: 200, body: { json: { data: `https://nexus-1.weur.tb-cdn.st/dl/x/f.mp3?token=${planted}` } } } }] }),
  );
  this.fixtureDir = dir;
  this.problems = (await scrub()).checkFixtureDir(dir);
});

Then(/^the fixture check fails and names the file$/, function () {
  assert.ok(this.problems.length > 0, 'the fixture check did not fail');
  assert.deepEqual([...new Set(this.problems.map((p) => p.file))], ['planted-link.json']);
});

When(/^every TorBox link in the fixtures carries "token=TEST-KEY"$/, async function () {
  const { readdirSync, readFileSync } = await import('node:fs');
  const all = readdirSync(FIXTURES())
    .filter((f) => f.endsWith('.json'))
    .map((f) => readFileSync(join(FIXTURES(), f), 'utf8'))
    .join('\n');
  const links = [...all.matchAll(/https:\/\/[^"]*tb-cdn\.st[^"]*/g)].map((m) => m[0]);
  assert.ok(links.length > 0, 'no TorBox link in the fixtures');
  for (const link of links) assert.match(link, /\?token=TEST-KEY$/);
  this.problems = (await scrub()).checkFixtureDir(FIXTURES());
});

Then(/^the fixture check passes$/, function () {
  assert.deepEqual(this.problems, []);
});

// ---------------------------------------------------------------- settings (DBR-403)
// The app's settings screen shows one row per manifest setting, in manifest order: an enum by the
// label of its current option, a secret as "Set" or "Not set" (design D1). A fresh install holds
// the defaults, so the rows come from the loaded plugin's own manifest.

When(/^the user opens the LibriVox detail screen$/, function () {
  const settings = lv(this).manifest.settings ?? [];
  this.settingsRows = settings.map((s) => {
    const shown = s.type === 'secret' ? 'Not set' : s.options.find((o) => o.value === s.default).label;
    return `${s.label}: ${shown}`;
  });
});

Then(
  /^the settings rows read "Download from: LibriVox \(archive\.org\)", "TorBox API key: Not set" and "Premiumize API key: Not set"$/,
  function () {
    assert.deepEqual(this.settingsRows, ['Download from: LibriVox (archive.org)', 'TorBox API key: Not set', 'Premiumize API key: Not set']);
  },
);

// ---------------------------------------------------------------- route and provider flow (DBR-404)
// These scenarios run the plugin with a FAKE provider (plugins/org.golpo.librivox/test/support/fake-entry.ts and
// fake-provider.ts: the real getDownload with a fake provider registered for both routes), in a MockHost with
// the settings of the scenario and the fake provider's answers as fixtures. No network, only the placeholder key.
// The real providers are tested on the recorded fixtures by DBR-405 to DBR-408.

const KEY = 'TEST-KEY';
const ITEM = 'secret_garden_librivox';
const RECORDING = '56';
const API = 'https://api.torbox.app/fake';
const TORRENT_URL = `https://archive.org/download/${ITEM}/${ITEM}_archive.torrent`;
const STORED = `debrid.torbox.${ITEM}`;
// A tiny valid torrent: only its `info` dictionary matters to the plugin.
const TORRENT = Buffer.from('d8:announce3:foo4:infod6:lengthi5e4:name1:x12:piece lengthi16e6:pieces20:AAAAAAAAAAAAAAAAAAAAee');

const dbr = (world) => {
  const s = lv(world);
  s.settings ??= {};
  s.entries ??= [];
  s.errors ??= [];
  return s;
};

const entry = (method, path, status, body = {}, headers = {}) => ({
  request: { method, url: `${API}/${path}` },
  response: { status, headers: { 'content-type': 'application/json', ...headers }, body: { json: body } },
});

/** The fake provider's answers for a provider that has nothing yet and takes the add. */
const adding = (status) => [entry('GET', 'find', 200, { id: null }), entry('GET', 'cached', 200, { cached: false }), entry('POST', 'add', 200, { id: 'T1' }), entry('GET', 'status?id=T1', 200, status)];

/** The 12 files of the direct route, as archive.org lists them: [{ name, size }], in section order. */
async function archiveFiles(world) {
  const s = dbr(world);
  if (s.archive) return s.archive;
  const mock = new s.sdk.MockHost({ manifest: s.manifest, fixturesDir: join(s.dir, 'fixtures'), clock: new s.sdk.MockClock() });
  const engine = await mock.load(await bundleOf(s), { entryPoints: ENTRY_POINTS });
  try {
    const dl = await engine.call('getDownload', [RECORDING]);
    s.archive = dl.files.map((f) => ({ name: decodeURIComponent(f.url.split('/').pop()), size: f.sizeBytes }));
  } finally {
    await engine.dispose();
  }
  return s.archive;
}

async function bundleOf(s) {
  // The fake-provider entry, or (a scenario of a real provider) the plugin's own entry with its real providers.
  const field = (s.realEntry || s.real) ? 'realBundle' : 'fakeBundle';
  if (!s[field]) {
    const built = await s.sdk.bundlePlugin({ projectDir: s.dir, entry: join(s.dir, (s.realEntry || s.real) ? 'src/index.ts' : 'test/support/fake-entry.ts') });
    assert.deepEqual(built.problems, [], 'the plugin entry did not bundle');
    s[field] = built.code;
  }
  return s[field];
}

/** A ready provider: add, status ready, the 12 files (optionally changed), and the links the callback names. */
async function ready(world, { files = (all) => all, links = (name) => `https://nexus-1.weur.tb-cdn.st/dl/${name}?token=${KEY}`, again } = {}) {
  const all = await archiveFiles(world);
  const listed = files(all);
  const linkEntries = [entry('POST', 'links?id=T1', 200, { links: all.map((f, i) => links(f.name, i, 0)) })];
  if (again) linkEntries.push(entry('POST', 'links?id=T1', 200, { links: all.map((f, i) => again(f.name, i)) }));
  return [...adding({ state: 'ready' }), entry('GET', 'files?id=T1', 200, { files: listed }), ...linkEntries];
}

/** Builds the host and engine of this scenario (once) from its settings, answers and stored id. */
async function engineFor(world) {
  const s = dbr(world);
  if (s.engine) return s.engine;
  const fixtures = [
    ...s.sdk.loadFixtureDir(join(s.dir, 'fixtures')),
    ...s.sdk.parseFixtureFile(
      JSON.stringify({ format: 1, fixtures: [{ request: { method: 'GET', url: TORRENT_URL }, response: { status: 200, body: { base64: TORRENT.toString('base64') } } }, ...s.entries] }),
      'debrid-steps',
    ),
  ];
  s.mock = new s.sdk.MockHost({ manifest: s.manifest, clock: s.clock, fixtures, settings: s.settings, onLog: (e) => s.logs.push(e) });
  if (s.preset) await s.mock.storage.set(s.presetKey ?? STORED, s.preset);
  s.engine = await s.mock.load(await bundleOf(s), { entryPoints: ENTRY_POINTS });
  return s.engine;
}

/** One getDownload call. Stores `s.result` or `s.error`; every error message is kept for the key scan. */
async function download(world) {
  const s = dbr(world);
  const engine = await engineFor(world);
  s.result = undefined;
  s.error = undefined;
  try {
    s.result = await engine.call('getDownload', [RECORDING]);
  } catch (e) {
    if (!(e instanceof s.sdk.PluginFault)) throw e;
    const t = e.thrown ?? {};
    s.error = { code: t.code ?? e.code, reason: t.reason ?? e.reason, retryAfterSeconds: t.retryAfterSeconds, message: e.message, fault: e };
    s.errors.push(e.message);
  }
  assertNoKeyAnywhere(s);
  return s;
}

/** The key must be in no log entry, no storage write and no error message. */
function assertNoKeyAnywhere(s) {
  assert.ok(!JSON.stringify(s.logs).includes(KEY), 'the key is in a log entry');
  assert.ok(!JSON.stringify(s.mock.calls.filter((c) => c.member.startsWith('storage.'))).includes(KEY), 'the key is in a storage write');
  for (const m of s.errors) assert.ok(!m.includes(KEY), 'the key is in an error message');
}

const fetched = (s) => s.mock.calls.filter((c) => c.member === 'fetch').map((c) => ({ url: String(c.args[0]), options: c.args[1] ?? {} }));
const apiCalls = (s, path) => fetched(s).filter((f) => f.url.startsWith(`${API}/${path}`));
const rejected = (s, code) => {
  assert.ok(s.error, `expected a rejection with ${code}, got ${JSON.stringify(s.result)?.slice(0, 200)}`);
  assert.equal(s.error.code, code, s.error.message);
};

// ---- Given: the route and what the fake provider holds
Given(/^the download route is "torbox" and the TorBox API key is set$/, function () {
  Object.assign(dbr(this).settings, { downloadRoute: 'torbox', torboxApiKey: KEY });
});
Given(/^the download route is "torbox" and no API key is set$/, function () {
  dbr(this).settings = { downloadRoute: 'torbox' };
});
Given(/^the download route is "premiumize" and only the TorBox API key is set$/, function () {
  dbr(this).settings = { downloadRoute: 'premiumize', torboxApiKey: KEY };
});
Given(/^the download route is "direct"$/, function () {
  dbr(this).settings = { downloadRoute: 'direct' };
});
Given(/^the download route is "torbox" and the provider has the item ready$/, async function () {
  const s = dbr(this);
  s.settings = { downloadRoute: 'torbox', torboxApiKey: KEY };
  s.entries = await ready(this);
});
Given(/^the download route is "torbox" and the provider's transfer is at 42%$/, function () {
  const s = dbr(this);
  s.settings = { downloadRoute: 'torbox', torboxApiKey: KEY };
  s.entries = adding({ state: 'running', percent: 42 });
});
Given(/^the download route is "torbox" and the provider reports the transfer as failed$/, function () {
  const s = dbr(this);
  s.settings = { downloadRoute: 'torbox', torboxApiKey: KEY };
  s.entries = adding({ state: 'failed' });
});
Given(/^the download route is "torbox" and TorBox returns a link on "([^"]+)"$/, async function (host) {
  const s = dbr(this);
  s.settings = { downloadRoute: 'torbox', torboxApiKey: KEY };
  s.entries = await ready(this, { links: (name, i) => (i === 3 ? `https://${host}/dl/${name}?token=${KEY}` : `https://nexus-1.weur.tb-cdn.st/dl/${name}?token=${KEY}`) });
});
Given(/^the download route is "torbox" and the provider id is stored and its transfer is still running$/, function () {
  const s = dbr(this);
  s.settings = { downloadRoute: 'torbox', torboxApiKey: KEY };
  s.preset = { id: 'T1', at: s.clock.now() };
  s.entries = [entry('GET', 'status?id=T1', 200, { state: 'running', percent: 42 })];
});
Given(/^the download route is "torbox" and the stored provider id is unknown to the provider$/, function () {
  const s = dbr(this);
  s.settings = { downloadRoute: 'torbox', torboxApiKey: KEY };
  s.preset = { id: 'OLD', at: s.clock.now() };
  s.entries = [
    entry('GET', 'status?id=OLD', 200, { state: 'missing' }),
    entry('GET', 'find', 200, { id: null }),
    entry('GET', 'cached', 200, { cached: false }),
    entry('POST', 'add', 200, { id: 'T1' }),
    entry('GET', 'status?id=T1', 200, { state: 'running', percent: 5 }),
  ];
});

// ---- When
When(/^the host calls getDownload for a 12-section recording$/, async function () {
  await download(this);
});
When(/^the user never opens the plugin settings and the host calls getDownload for a 12-section recording$/, async function () {
  await download(this);
});
When(/^the provider lists a chosen file with a size different from the archive metadata$/, async function () {
  const s = dbr(this);
  s.entries = await ready(this, { files: (all) => all.map((f, i) => (i === 2 ? { ...f, size: f.size + 1 } : f)) });
  await download(this);
});
When(/^a chosen file is missing from the provider's file list$/, async function () {
  const s = dbr(this);
  s.entries = await ready(this, { files: (all) => all.filter((_, i) => i !== 4) });
  await download(this);
});
When(/^the provider's API cannot be reached$/, async function () {
  dbr(this).entries = [{ request: { method: 'GET', url: `${API}/find` }, failure: { reason: 'offline' } }];
  await download(this);
});
When(/^TorBox answers 500 to every request$/, async function () {
  dbr(this).entries = [entry('GET', 'find', 500)];
  await download(this);
});
When(/^the plugin fetches archive\.org metadata or the torrent file during a provider download$/, async function () {
  dbr(this).entries = await ready(this);
  await download(this);
});
When(/^the host refreshes the descriptor after expiresAt$/, async function () {
  const s = dbr(this);
  s.entries = await ready(this, { again: (name) => `https://nexus-2.weur.tb-cdn.st/dl2/${name}?token=${KEY}` });
  s.first = (await download(this)).result;
  assert.ok(s.first, 'the first call returned no descriptor');
  s.clock.advance(51 * 60 * 1000);
  await download(this);
});

// ---- Then
Then(/^getDownload rejects with "auth-required" and the message "No (TorBox|Premiumize) API key is set"$/, function (label) {
  const s = dbr(this);
  rejected(s, 'auth-required');
  assert.match(s.error.message, new RegExp(`No ${label} API key is set`));
});
Then(/^no request is made and the book screen offers "Plugin settings"$/, function () {
  // The host shows "Plugin settings" for auth-required from a plugin without an account (design D5).
  const s = dbr(this);
  assert.deepEqual(fetched(s), []);
  assert.equal(s.error.code, 'auth-required');
});
Then(/^no request goes to TorBox$/, function () {
  const s = dbr(this);
  assert.deepEqual(fetched(s), []);
  assert.deepEqual(
    s.mock.calls.filter((c) => c.member === 'settings.secret').map((c) => c.args[0]),
    ['premiumizeApiKey'],
  );
});
Then(/^the descriptor holds archive\.org URLs exactly as before this change$/, function () {
  const s = dbr(this);
  assert.ok(!s.error, s.error?.message);
  assert.equal(s.result.files.length, 12);
  for (const f of s.result.files) assert.ok(f.url.startsWith(`https://archive.org/download/${ITEM}/`), f.url);
  assert.equal(s.result.expiresAt, undefined);
  assert.ok(!s.mock.calls.some((c) => c.member === 'settings.secret'), 'a direct download read a key');
  assert.deepEqual(fetched(s).filter((f) => f.url.includes('/fake/') || f.url.includes('_archive.torrent')), []);
});
Then(/^each descriptor file carries its archive size and no checksum$/, async function () {
  const s = dbr(this);
  const all = await archiveFiles(this);
  assert.deepEqual(
    s.result.files.map((f) => f.sizeBytes),
    all.map((f) => f.size),
  );
  for (const f of s.result.files) {
    assert.ok(Number.isInteger(f.sizeBytes) && f.sizeBytes > 0);
    assert.equal(f.sha256, undefined);
  }
});
Then(/^getDownload rejects with "network" and the message "TorBox's copy does not match archive\.org"$/, function () {
  const s = dbr(this);
  rejected(s, 'network');
  assert.match(s.error.message, /TorBox's copy does not match archive\.org/);
});
Then(/^getDownload rejects with "not-entitled" and a message naming the missing file$/, async function () {
  const s = dbr(this);
  rejected(s, 'not-entitled');
  assert.ok(s.error.message.includes((await archiveFiles(this))[4].name), s.error.message);
});
Then(/^getDownload rejects with the host's "network" error, unchanged$/, function () {
  const s = dbr(this);
  rejected(s, 'network');
  assert.equal(s.error.reason, 'offline');
});
Then(/^getDownload rejects with "network" and the plugin makes no request for archive\.org file URLs$/, function () {
  const s = dbr(this);
  rejected(s, 'network');
  assert.deepEqual(
    fetched(s).filter((f) => f.url.endsWith('.mp3')),
    [],
  );
});
Then(/^that request carries no Authorization header and no key$/, function () {
  const s = dbr(this);
  assert.ok(s.result, s.error?.message);
  const archive = fetched(s).filter((f) => /^https:\/\/(archive|librivox)\.org\//.test(f.url));
  assert.ok(archive.some((f) => f.url.startsWith('https://archive.org/metadata/')) && archive.some((f) => f.url === TORRENT_URL), 'metadata and torrent were not both fetched');
  for (const f of archive) {
    assert.deepEqual(Object.keys(f.options.headers ?? {}), [], f.url);
    assert.ok(!f.url.includes(KEY));
  }
});
Then(/^getDownload rejects with "rate-limited" and retryAfterSeconds (\d+)$/, function (seconds) {
  const s = dbr(this);
  rejected(s, 'rate-limited');
  assert.equal(s.error.retryAfterSeconds, Number(seconds));
});
Then(/^the message contains "42%"$/, function () {
  assert.match(dbr(this).error.message, /42%/);
});
Then(/^getDownload rejects with "network" and the message "TorBox could not fetch this recording"$/, function () {
  const s = dbr(this);
  rejected(s, 'network');
  assert.match(s.error.message, /TorBox could not fetch this recording/);
});
Then(/^the stored provider id is removed$/, async function () {
  assert.equal(await dbr(this).mock.storage.get(STORED), null);
});
Then(/^the plugin asks the provider for fresh links and returns the same files with new URLs$/, function () {
  const s = dbr(this);
  assert.ok(s.result, s.error?.message);
  assert.deepEqual(
    s.result.files.map((f) => f.sizeBytes),
    s.first.files.map((f) => f.sizeBytes),
  );
  assert.notDeepEqual(
    s.result.files.map((f) => f.url),
    s.first.files.map((f) => f.url),
  );
  assert.equal(apiCalls(s, 'links').length, 2);
  assert.equal(apiCalls(s, 'add').length, 1, 'the refresh added the torrent again');
});
When(/^the host calls getDownload while TorBox returns a link that starts with each of these:$/, async function (table) {
  const s = dbr(this);
  s.settings = { downloadRoute: 'torbox', torboxApiKey: KEY };
  s.unsafe = [];
  for (const { start } of table.hashes()) {
    await s.engine?.dispose(); // a fresh plugin for each link
    s.engine = undefined;
    s.entries = await ready(this, { links: (name, i) => `${i === 3 ? start : 'https://nexus-1.weur.tb-cdn.st'}/dl/${name}?token=${KEY}` });
    const before = s.logs.length;
    await download(this);
    s.unsafe.push({ start, result: s.result, error: s.error, warns: s.logs.slice(before).filter((e) => e.level === 'warn') });
  }
});
Then(/^the descriptor has 12 files and one of them is on "([^"]+)"$/, function (host) {
  const s = dbr(this);
  assert.ok(s.result, s.error?.message);
  assert.equal(s.result.files.length, 12);
  assert.equal(s.result.files.filter((f) => new URL(f.url).host === host).length, 1);
});
Then(/^the plugin itself sent no request to "([^"]+)"$/, function (host) {
  assert.deepEqual(fetched(dbr(this)).filter((f) => new URL(f.url).host === host), []);
});
Then(/^every call rejects with "network" and the message "(TorBox returned a link that is not usable)"$/, function (message) {
  const calls = dbr(this).unsafe;
  assert.ok(calls.length > 0);
  for (const { start, result, error } of calls) {
    assert.equal(result, undefined, start);
    assert.equal(error?.code, 'network', start);
    assert.ok(error.message.endsWith(message), error.message);
  }
});
Then(/^each call wrote one warn entry with no part of the link$/, function () {
  for (const { start, warns } of dbr(this).unsafe) {
    assert.equal(warns.length, 1, start);
    const text = JSON.stringify(warns[0]);
    assert.ok(!/https?:|token|\?|\/dl\//.test(text), text);
    assert.ok(!text.includes(new URL(start).hostname), text);
  }
});
Then(/^no descriptor is returned$/, function () {
  assert.equal(dbr(this).result, undefined);
});
Then(/^the plugin only reads the status and adds nothing$/, function () {
  const s = dbr(this);
  const urls = fetched(s).map((f) => f.url);
  assert.ok(urls.includes(`${API}/status?id=T1`));
  assert.equal(apiCalls(s, 'add').length, 0);
  assert.ok(!urls.includes(TORRENT_URL), 'the torrent was fetched again');
  assert.equal(apiCalls(s, 'find').length, 0);
});
Then(/^the plugin forgets the stored id and goes through the add step again in the same call$/, async function () {
  const s = dbr(this);
  const urls = fetched(s).map((f) => f.url);
  assert.ok(urls.indexOf(`${API}/status?id=OLD`) >= 0 && urls.indexOf(`${API}/status?id=OLD`) < urls.indexOf(`${API}/add`));
  assert.equal(apiCalls(s, 'add').length, 1);
  assert.deepEqual((await s.mock.storage.get(STORED)).id, 'T1');
});

// ---------------------------------------------------------------- Premiumize on the real provider (DBR-406)
// The plugin's own entry (src/index.ts) with the real Premiumize provider, on answers written here in the shape of the
// recorded fixtures (fixtures/debrid/premiumize-*.json). The torrent is the tiny test torrent of this file.

const PM = 'https://www.premiumize.me/api';
const pm = (method, path, body, status = 200) => ({
  request: { method, url: `${PM}/${path}` },
  response: { status, headers: { 'content-type': 'application/json' }, body: { json: body } },
});
const PM_ERROR = (code, message) => ({ status: 'error', message, code });
const NO_TRANSFERS = pm('GET', 'transfer/list', { status: 'success', transfers: [] });
const NOT_CACHED = pm('POST', 'cache/check', { status: 'success', response: [false], transcoded: [false], filename: [null], filesize: [null] });
const finished = () =>
  pm('GET', 'transfer/list', { status: 'success', transfers: [{ id: 'PM1', name: 'x', message: null, status: 'finished', progress: null, src: 'magnet:?xt=urn:btih:abc', folder_id: 'PMF1', file_id: null }] });
const folderOf = async (world) =>
  pm('GET', 'folder/list?id=PMF1', {
    status: 'success',
    content: (await archiveFiles(world)).map((f, i) => ({ id: `F${i}`, name: f.name, type: 'file', size: f.size, mime_type: 'audio/mpeg', crc32: '00000000', created_at: 1900000000, link: `https://0-cdn2-ovh-fra.energycdn.com/cdn3sto/fixture/${i}/${f.name}`, directlink: 'x', stream_link: null, unpackable: false })),
    name: 'x',
    parent_id: 'P',
    folder_id: 'PMF1',
  });

Given(/^the download route is "premiumize" and the Premiumize API key is set$/, function () {
  const s = dbr(this);
  s.realEntry = true;
  Object.assign(s.settings, { downloadRoute: 'premiumize', premiumizeApiKey: KEY });
});
Given(/^the download route is "premiumize" and the provider has the item ready$/, async function () {
  const s = dbr(this);
  s.realEntry = true;
  s.settings = { downloadRoute: 'premiumize', premiumizeApiKey: KEY };
  // The account already holds the transfer, found by its magnet's info hash.
  const { createHash } = await import('node:crypto');
  const info = TORRENT.subarray(TORRENT.indexOf('4:info') + 6, TORRENT.length - 1);
  const hash = createHash('sha1').update(info).digest('hex');
  const held = finished();
  held.response.body.json.transfers[0].src = `magnet:?xt=urn:btih:${hash}`;
  s.entries = [held, await folderOf(this)];
});
When(/^Premiumize answers status "error" with code "authentication_failed"$/, async function () {
  dbr(this).entries = [pm('GET', 'transfer/list', PM_ERROR('authentication_failed', 'Not logged in.'))];
  await download(this);
});
When(/^Premiumize answers status "error" with code "account_limit_reached"$/, async function () {
  dbr(this).entries = [NO_TRANSFERS, NOT_CACHED, pm('POST', 'transfer/create', PM_ERROR('account_limit_reached', 'Your account limit is reached.'))];
  await download(this);
});
When(/^a Premiumize download runs from getDownload to a verified file$/, async function () {
  const s = dbr(this);
  s.entries = [NO_TRANSFERS, NOT_CACHED, pm('POST', 'transfer/create', { status: 'success', id: 'PM1', name: 'x', type: 'torrent' }), finished(), await folderOf(this)];
  await download(this);
});
Then(/^getDownload rejects with "auth-required" and the message "Premiumize did not accept the API key"$/, function () {
  const s = dbr(this);
  rejected(s, 'auth-required');
  assert.match(s.error.message, /Premiumize did not accept the API key/);
});
Then(/^getDownload rejects with "not-entitled" and a message that says the Premiumize account limit is reached$/, function () {
  const s = dbr(this);
  rejected(s, 'not-entitled');
  assert.match(s.error.message, /Premiumize account limit is reached/);
});
Then(/^no request to a CDN host carries the key in its URL or headers$/, function () {
  const s = dbr(this);
  assert.ok(s.result, s.error?.message);
  const sent = fetched(s);
  assert.ok(sent.some((f) => f.url.startsWith(`${PM}/transfer/create`)), 'the flow did not reach the add');
  for (const f of sent) {
    const carriesKey = f.url.includes(KEY) || JSON.stringify(f.options.headers ?? {}).includes(KEY);
    if (carriesKey) assert.equal(new URL(f.url).host, 'www.premiumize.me', f.url);
    assert.ok(!new URL(f.url).host.endsWith('energycdn.com'), `a request went to a CDN host: ${new URL(f.url).host}`);
  }
  for (const f of s.result.files) assert.ok(!f.url.includes(KEY) && new URL(f.url).host.endsWith('.energycdn.com'), 'a descriptor URL is wrong');
});
Then(/^a descriptor is returned in this call and no torrent is uploaded$/, function () {
  const s = dbr(this);
  assert.ok(s.result, s.error?.message);
  assert.equal(s.result.files.length, 12);
  assert.ok(!fetched(s).some((f) => f.url.startsWith(`${PM}/transfer/create`)), 'a torrent was uploaded');
});

// ---------------------------------------------------------------- the real TorBox provider (DBR-405)
// These steps run the plugin's own entry (src/index.ts, the real TorBox provider) in the MockHost with TorBox answers
// written as fixtures on the real API paths. The torrent is the tiny one above; its info hash is computed here.

const TB = 'https://api.torbox.app/v1/api/torrents';
const INFO = 'd6:lengthi5e4:name1:x12:piece lengthi16e6:pieces20:AAAAAAAAAAAAAAAAAAAAe';
const INFO_HASH = createHash('sha1').update(INFO).digest('hex');
const tbJson = (status, body, headers = {}) => ({ status, headers: { 'content-type': 'application/json', ...headers }, body: { json: body } });
const tbOk = (data) => tbJson(200, { success: true, error: null, detail: 'ok', data });
const tbEntry = (method, path, response) => ({ request: { method, url: `${TB}/${path}` }, response });

function realMode(world, settings = { downloadRoute: 'torbox', torboxApiKey: KEY }) {
  const s = dbr(world);
  s.real = true;
  s.settings = settings;
  return s;
}

/** A TorBox account that has nothing, takes the add, and answers `myitem` with `item(files)`. */
async function tbAdding(world, item) {
  const files = await archiveFiles(world);
  return [
    tbEntry('GET', 'mylist?bypass_cache=true', tbOk([])),
    tbEntry('GET', `checkcached?hash=${INFO_HASH}&format=list&list_files=true`, tbOk([])),
    tbEntry('POST', 'createtorrent', tbOk({ torrent_id: 4201, hash: INFO_HASH })),
    tbEntry('GET', 'myitem?id=4201&bypass_cache=true', tbOk(item(files))),
  ];
}

const tbItem = (state, finished, present, files = []) => ({
  id: 4201,
  hash: INFO_HASH,
  name: ITEM,
  progress: present ? 1 : 0.3,
  download_state: state,
  download_finished: finished,
  download_present: present,
  files: present ? files.map((f, i) => ({ id: i + 1, short_name: f.name, name: `${ITEM}/${f.name}`, size: f.size, mimetype: 'audio/mpeg', md5: '' })) : [],
});

async function tbReady(world, region = 'weur') {
  const files = await archiveFiles(world);
  return [
    ...(await tbAdding(world, (all) => tbItem('completed', true, true, all))),
    tbEntry('POST', `requestdl/batch?token=${KEY}&torrent_id=4201&redirect=false`, tbOk(files.map((f, i) => ({ file_id: i + 1, success: true, url: `https://nexus-1.${region}.tb-cdn.st/dl/${f.name}?token=${KEY}`, error: null })))),
  ];
}

When(/^TorBox answers 401 with "BAD_TOKEN"$/, async function () {
  const s = realMode(this);
  s.entries = [tbEntry('GET', 'mylist?bypass_cache=true', tbJson(401, { success: false, error: 'BAD_TOKEN', detail: 'Invalid authentication token.', data: null }))];
  await download(this);
});
Then(/^getDownload rejects with "auth-required" and the message "TorBox did not accept the API key"$/, function () {
  const s = dbr(this);
  rejected(s, 'auth-required');
  assert.match(s.error.message, /TorBox did not accept the API key$/);
});
When(/^TorBox answers 429 with "Retry-After: 45"$/, async function () {
  const s = realMode(this);
  s.entries = [tbEntry('GET', 'mylist?bypass_cache=true', tbJson(429, { success: false, error: 'RATE_LIMIT_EXCEEDED', detail: '300 per 1 minute', data: null }, { 'retry-after': '45' }))];
  await download(this);
});
Given(/^the download route is "torbox" and TorBox reports download_finished true and download_present false$/, async function () {
  const s = realMode(this);
  s.entries = await tbAdding(this, () => tbItem('uploading (no peers)', true, false));
});
Given(/^the download route is "torbox" and the provider has never seen the item$/, async function () {
  const s = realMode(this);
  s.entries = await tbAdding(this, () => tbItem('downloading', false, false));
});
When(/^a TorBox download runs from getDownload to a verified file$/, async function () {
  const s = realMode(this);
  s.entries = await tbReady(this);
  await download(this);
  assert.ok(s.result, s.error?.message);
});
Then(/^every request that carries the key goes to api\.torbox\.app, and each file link is one TorBox handed out$/, function () {
  const s = dbr(this);
  const carrying = fetched(s).filter((f) => f.url.includes(KEY) || Object.keys(f.options.headers ?? {}).some((n) => n.toLowerCase() === 'authorization'));
  assert.ok(carrying.length > 0, 'no request carried the key');
  for (const f of carrying) assert.equal(new URL(f.url).host, 'api.torbox.app', 'the key went elsewhere');
  assertHandedOut(s);
});
Then(/^every request the plugin sent went to a host its manifest names$/, function () {
  const s = dbr(this);
  const urls = fetched(s).map((f) => new URL(f.url));
  assert.ok(urls.length > 0);
  // `*` in the manifest names no host: only the other entries count here.
  for (const url of urls) assert.ok(url.protocol === 'https:' && hostAllowed(url.hostname, s.manifest.permissions.network), `a request went to ${url.hostname}`);
});
Then(/^no file URL is on api\.torbox\.app$/, function () {
  const s = dbr(this);
  assert.ok(s.result, s.error?.message);
  assert.equal(s.result.files.length, 12);
  for (const f of s.result.files) assert.notEqual(new URL(f.url).host, 'api.torbox.app');
});
/** Every file URL is, unchanged, a link of the provider's scripted answers. */
function assertHandedOut(s) {
  const answers = JSON.stringify(s.entries);
  assert.ok(s.result.files.length > 0);
  for (const f of s.result.files) assert.ok(answers.includes(JSON.stringify(f.url)), 'a file URL that the provider did not hand out');
}
Then(/^every file URL is one the provider handed out, expiresAt is set and no file has headers$/, function () {
  const s = dbr(this);
  assert.ok(s.result, s.error?.message);
  assertHandedOut(s);
  for (const f of s.result.files) assert.equal(f.headers, undefined);
  assert.ok(Number.isFinite(Date.parse(s.result.expiresAt)), 'expiresAt is not set');
});
Then(/^with Premiumize no URL contains the key$/, function () {
  // Premiumize links carry no key; TorBox links carry it as `token` by design (D7). Checked for a Premiumize route only.
  const s = dbr(this);
  if (s.settings.downloadRoute !== 'premiumize') return;
  for (const f of s.result.files) assert.ok(!f.url.includes(KEY), 'a Premiumize URL carries the key');
});
Then(/^the descriptor lists the same 64 kbps files, in the same order, with the same sizes as the direct descriptor and only the URLs differ$/, async function () {
  const s = dbr(this);
  assert.ok(s.result, s.error?.message);
  const direct = await archiveFiles(this);
  assert.deepEqual(
    s.result.files.map((f) => decodeURIComponent(new URL(f.url).pathname.split('/').pop())),
    direct.map((f) => f.name),
  );
  assert.deepEqual(
    s.result.files.map((f) => f.sizeBytes),
    direct.map((f) => f.size),
  );
});
Then(/^the archive's torrent is uploaded once and the provider's id is stored under the item identifier$/, async function () {
  const s = dbr(this);
  assert.equal(fetched(s).filter((f) => f.url === `${TB}/createtorrent`).length, 1);
  assert.equal(fetched(s).filter((f) => f.url === TORRENT_URL).length, 1);
  assert.equal((await s.mock.storage.get(STORED)).id, '4201');
});

// ---------------------------------------------------------------- provider answers are not cached (DBR-407)
// A TorBox flow on the real provider from add to ready: the first call adds the archive's torrent and is told to come
// back, the second finds the item ready and returns the links. Then every storage write is checked. The full proof over
// every flow of both providers is the plugin's test/no-secrets.test.ts.

Given(/^the download route is "torbox" and a flow runs from add to ready$/, async function () {
  const s = realMode(this);
  const files = await archiveFiles(this);
  s.entries = [
    tbEntry('GET', 'mylist?bypass_cache=true', tbOk([])),
    tbEntry('GET', `checkcached?hash=${INFO_HASH}&format=list&list_files=true`, tbOk([])),
    tbEntry('POST', 'createtorrent', tbOk({ torrent_id: 4201, hash: INFO_HASH })),
    // First the transfer is running, then (the next call) ready.
    tbEntry('GET', 'myitem?id=4201&bypass_cache=true', tbOk(tbItem('downloading', false, false))),
    tbEntry('GET', 'myitem?id=4201&bypass_cache=true', tbOk(tbItem('completed', true, true, files))),
    tbEntry('POST', `requestdl/batch?token=${KEY}&torrent_id=4201&redirect=false`, tbOk(files.map((f, i) => ({ file_id: i + 1, success: true, url: `https://nexus-1.weur.tb-cdn.st/dl/${f.name}?token=${KEY}`, error: null })))),
  ];
});

When(/^the flow has finished$/, async function () {
  const s = dbr(this);
  await download(this);
  rejected(s, 'rate-limited');
  await download(this);
  assert.ok(s.result, s.error?.message);
  assert.equal(fetched(s).filter((f) => f.url === `${TB}/createtorrent`).length, 1);
});

Then(/^no host\.storage key or value written by the plugin contains the key or a download link$/, function () {
  const s = dbr(this);
  const writes = s.mock.calls.filter((c) => c.member === 'storage.set' || c.member === 'storage.remove');
  assert.ok(writes.some((c) => c.args[0] === STORED), 'the provider id was not stored');
  const links = s.result.files.map((f) => f.url);
  const keyForms = [KEY, encodeURIComponent(KEY), Buffer.from(KEY).toString('base64'), Buffer.from(KEY).toString('hex')];
  for (const c of writes) {
    const text = JSON.stringify(c.args);
    for (const k of keyForms) assert.ok(!text.includes(k), `a storage write holds the key: ${c.args[0]}`);
    for (const link of links) {
      const u = new URL(link);
      assert.ok(!text.includes(u.host + u.pathname) && !text.includes(u.search), `a storage write holds a download link: ${c.args[0]}`);
    }
    assert.ok(!/tb-cdn\.st|token=|api\.torbox\.app/.test(text), `a storage write holds a provider URL: ${c.args[0]}`);
    const key = String(c.args[0]);
    assert.ok(key === STORED || key.startsWith('lv1.'), `unexpected storage key ${key}`);
    // Tasks 7.7 and 7.8: the one number `reached` (when the provider last showed a sign of its fetch) may join `{ id, at }`.
    if (key === STORED && c.member === 'storage.set') {
      assert.ok(['at,id', 'at,id,reached'].includes(Object.keys(c.args[1]).sort().join(',')));
      assert.ok(c.args[1].reached === undefined || typeof c.args[1].reached === 'number');
    }
  }
});

// ---------------------------------------------------------------- preparing detail (DBR-703)
// Design D15: the `preparing` detail of a still-preparing answer (provider label, progress, stage), read from the thrown
// record of the real entry's `getDownload`. Premiumize answers come from a stored transfer id (`PM1`) read from
// `transfer/list`; TorBox answers go through the add flow of `tbAdding` and its `myitem` answer.

const PM_STORED = `debrid.premiumize.${ITEM}`;
const pmTransfer = (status, progress, message) => ({
  id: 'PM1',
  name: 'x',
  message,
  status,
  progress,
  src: 'magnet:?xt=urn:btih:abc',
  folder_id: null,
  file_id: null,
});
function premiumizeReports(world, status, progress, message) {
  const s = dbr(world);
  s.realEntry = true;
  s.settings = { downloadRoute: 'premiumize', premiumizeApiKey: KEY };
  s.preset = { id: 'PM1', at: s.clock.now() };
  s.presetKey = PM_STORED;
  s.entries = [pm('GET', 'transfer/list', { status: 'success', transfers: [pmTransfer(status, progress, message)] })];
}
async function torboxReports(world, state, progress) {
  const s = realMode(world);
  s.entries = await tbAdding(world, () => ({ ...tbItem(state, false, false), progress }));
}

Given(/^the download route is "premiumize" and Premiumize reports the transfer "([^"]+)" at progress ([\d.]+) with the message "([^"]+)"$/, function (status, progress, message) {
  premiumizeReports(this, status, Number(progress), message);
});
Given(/^the download route is "premiumize" and Premiumize reports the transfer "([^"]+)" with the message "([^"]+)"$/, function (status, message) {
  premiumizeReports(this, status, 0.9, message);
});
Given(/^the download route is "premiumize" and Premiumize reports the transfer "([^"]+)"$/, function (status) {
  premiumizeReports(this, status, 0, 'in queue');
});
Given(/^the download route is "torbox" and TorBox reports download_state "([^"]+)" at progress ([\d.]+)$/, async function (state, progress) {
  await torboxReports(this, state, Number(progress));
});

/** The detail the host would keep, after the app's own rules (labels of the manifest's enum options, range, closed set). */
function preparingOf(world) {
  const s = dbr(world);
  rejected(s, 'rate-limited');
  const detail = s.error.fault.thrown?.preparing;
  assert.ok(detail, 'the rejection carries no preparing detail');
  const verdict = s.mock.judgePreparing(detail);
  assert.deepEqual(verdict.dropped, [], 'the host would drop part of the detail');
  assert.deepEqual(verdict.kept, detail);
  return detail;
}
Then(/^the preparing detail is provider "([^"]+)", progress ([\d.]+) and stage "([^"]+)"$/, function (provider, progress, stage) {
  assert.deepEqual(preparingOf(this), { provider, progress: Number(progress), stage });
});
Then(/^the preparing detail is provider "([^"]+)" and stage "([^"]+)", with no progress$/, function (provider, stage) {
  assert.deepEqual(preparingOf(this), { provider, stage });
});

// Every still-preparing flow of both providers: the states of design D15, on the recorded answers' shape.
const PREPARING_FLOWS = [
  ['torbox', 'downloading', 0.4, false],
  ['torbox', 'uploading (no peers)', 1, true],
  ['torbox', 'stalled (no seeds)', 0, false],
  ['torbox', 'stalled (no seeds)', 0.936, false],
  ['premiumize', 'running', 0.4, 'from 0 peer'],
  ['premiumize', 'running', 0.9, 'File 2 of 3 uploaded'],
  ['premiumize', 'queued', 0, 'in queue'],
];
const PROVIDER_TEXT = ['from 0 peer', 'File 2 of 3 uploaded', 'in queue', 'uploading', 'stalled', 'downloading'];
When(/^every fixture flow that rejects with a preparing detail runs$/, async function () {
  const s = dbr(this);
  s.details = [];
  for (const [provider, state, progress, extra] of PREPARING_FLOWS) {
    // A fresh scenario state for each flow: its own host, engine, settings and answers.
    for (const field of ['engine', 'mock', 'preset', 'presetKey', 'realEntry', 'real', 'error', 'result']) s[field] = undefined;
    s.logs = [];
    s.errors = [];
    if (provider === 'torbox') {
      const item = { ...tbItem(state, extra === true, false), progress };
      realMode(this);
      s.entries = await tbAdding(this, () => item);
    } else {
      premiumizeReports(this, state, progress, extra);
    }
    await download(this);
    s.details.push({ provider, state, detail: preparingOf(this) });
  }
});
Then(/^each preparing detail has only the members provider, progress and stage$/, function () {
  const { details } = dbr(this);
  assert.equal(details.length, PREPARING_FLOWS.length);
  for (const { detail } of details) assert.ok(Object.keys(detail).every((k) => ['provider', 'progress', 'stage'].includes(k)), JSON.stringify(detail));
});
Then(/^each preparing detail's provider is an option label of the manifest's downloadRoute setting$/, function () {
  const s = dbr(this);
  const labels = s.manifest.settings.find((x) => x.key === 'downloadRoute').options.map((o) => o.label);
  for (const { provider, detail } of s.details) {
    assert.ok(labels.includes(detail.provider), detail.provider);
    assert.equal(detail.provider, provider === 'torbox' ? 'TorBox' : 'Premiumize');
  }
});
Then(/^no preparing detail value contains the key, a URL, a provider id or a provider message$/, function () {
  for (const { detail } of dbr(this).details) {
    const text = JSON.stringify(detail);
    for (const word of [KEY, 'http', '4201', 'PM1', ITEM, ...PROVIDER_TEXT]) assert.ok(!text.includes(word), `${word} in ${text}`);
  }
});
