// `make record-fixtures` against a stand-in service on 127.0.0.1 (no real service is asked): the committed answers are
// served back, so a run with no planted change reports nothing, and a planted change is reported while `git status`
// stays as it was. Also: a 429 stops the run, an answer over the size limit stops it, pauses are asked for, secrets
// in an answer never reach a recording, only the live hosts are asked, and the command refuses under CI.
// Needs the SDK build (npm --prefix packages/plugin_sdk run build). Run: make test-tools-record.
import assert from 'node:assert/strict';
import { execFileSync, spawnSync } from 'node:child_process';
import { mkdtempSync, readFileSync, readdirSync, rmSync } from 'node:fs';
import http from 'node:http';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { after, test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { PLUGINS, REPO_ROOT, compareAnswer, record, recordedEntries } from '../run.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const { parseFixtureFile } = await import(join(REPO_ROOT, 'packages/plugin_sdk/dist/harness/fixtures.js'));
const LIVE_HOSTS = ['librivox.org', 'archive.org', 'openlibrary.org'];
const LIBRIVOX = PLUGINS[0];
const DETAILS_URL = 'https://librivox.org/api/feed/audiobooks?format=json&extended=1&id=56';
const DRACULA_302 = 'https://archive.org/download/dracula_librivox/dracula_01_stoker_64kb.mp3';

const scratch = [];
after(() => {
  for (const dir of scratch.splice(0)) rmSync(dir, { recursive: true, force: true });
});

const gitStatus = () => execFileSync('git', ['-C', REPO_ROOT, 'status', '--porcelain'], { encoding: 'utf8' });

/** The committed answers of every entry the command asks, keyed by path and query as the stand-in sees them. */
function truthTable(plugins) {
  const table = new Map();
  for (const plugin of plugins) {
    for (const entry of recordedEntries(plugin)) {
      const u = new URL(entry.url);
      const { response } = entry.committed;
      const headers = {};
      for (const [name, value] of Object.entries(response.headers ?? {})) headers[name] = Array.isArray(value) ? value : [value];
      let body = Buffer.alloc(0);
      if (typeof response.body === 'string') body = Buffer.from(response.body);
      else if (response.body !== undefined && 'json' in response.body) body = Buffer.from(JSON.stringify(response.body.json));
      else if (response.body !== undefined && 'base64' in response.body) body = Buffer.from(response.body.base64, 'base64');
      const key = `${u.pathname}${u.search}`;
      const list = table.get(key) ?? [];
      list.push({ url: entry.url, status: response.status, headers, body });
      table.set(key, list);
    }
  }
  return table;
}

/**
 * A stand-in service on 127.0.0.1. Answers each path with the committed answers (first unused, then the last one
 * again). `respond(hitNumber, url, answer)` may change an answer; hits, in-flight peaks and the paths are kept.
 */
async function startStandIn(plugins, respond = (_n, _url, answer) => answer) {
  const table = truthTable(plugins);
  const used = new Map();
  const hits = [];
  let inFlight = 0;
  let peak = 0;
  const server = http.createServer((req, res) => {
    inFlight += 1;
    peak = Math.max(peak, inFlight);
    hits.push({ method: req.method, path: req.url, headers: { ...req.headers } });
    res.on('finish', () => {
      inFlight -= 1;
    });
    const list = table.get(req.url);
    if (list === undefined) {
      res.writeHead(404, { 'content-type': 'text/plain' });
      res.end('no committed answer');
      return;
    }
    const index = Math.min(used.get(req.url) ?? 0, list.length - 1);
    used.set(req.url, index + 1);
    const committed = list[index];
    const answer = respond(hits.length, committed.url, {
      status: committed.status,
      headers: structuredClone(committed.headers),
      body: Buffer.from(committed.body),
    });
    res.writeHead(answer.status, answer.headers);
    res.end(answer.body);
  });
  await new Promise((done) => server.listen(0, '127.0.0.1', done));
  const { port } = server.address();
  return {
    hits,
    peak: () => peak,
    close: () => new Promise((done) => server.close(done)),
    port,
  };
}

/** The app-shaped transport the command takes, pointed at the stand-in. It refuses any host that is not a live one. */
function standInTransport(port, attempted) {
  return async (request) => {
    const u = new URL(request.url);
    attempted.push(request.url);
    if (u.protocol !== 'https:' || !LIVE_HOSTS.includes(u.hostname)) throw new Error(`test refuses to ask ${u.href}`);
    const res = await fetch(`http://127.0.0.1:${port}${u.pathname}${u.search}`, {
      method: request.method,
      headers: request.headers,
      redirect: 'manual',
    });
    const headers = {};
    for (const [name, value] of res.headers) headers[name] = [value];
    return { status: res.status, headers, body: new Uint8Array(await res.arrayBuffer()) };
  };
}

async function run({ plugins = PLUGINS, respond, pauseMs = 0, maxBytes, sleep } = {}) {
  const standIn = await startStandIn(plugins, respond);
  const attempted = [];
  const buildDir = mkdtempSync(join(tmpdir(), 'golpo-record-fixtures-test-'));
  scratch.push(buildDir);
  const lines = [];
  try {
    const result = await record({
      buildDir,
      plugins,
      transport: standInTransport(standIn.port, attempted),
      pauseMs,
      sleep,
      maxBytes,
      out: (line) => lines.push(line),
    });
    return { result, lines, buildDir, hits: standIn.hits, peak: standIn.peak(), attempted };
  } finally {
    await standIn.close();
  }
}

function recordedText(buildDir, plugin, file) {
  return readFileSync(join(buildDir, 'record-fixtures', plugin.id, file), 'utf8');
}

test('answers that match the committed fixtures report no difference, and the files parse with the SDK reader', async () => {
  const before = gitStatus();
  const { result, lines, buildDir, attempted } = await run();
  assert.equal(result.stopped, undefined);
  assert.equal(result.answered, result.total);
  assert.ok(result.total >= 25, `expected every recorded entry to be asked, got ${result.total}`);
  assert.deepEqual(result.differences, []);
  assert.ok(lines.includes('no differences from the committed fixtures'), lines.join('\n'));
  for (const line of [
    'not recorded: org.golpo.gutenberg (no tool fetches gutenberg.org)',
    'not recorded: the debrid services TorBox and Premiumize (their answers hold personal data and keys)',
  ]) {
    assert.ok(lines.includes(line), line);
  }
  for (const plugin of PLUGINS) {
    for (const file of readdirSync(join(REPO_ROOT, plugin.dir)).filter((n) => n.endsWith('.json'))) {
      if (plugin.skipFiles.includes(file)) continue;
      if (recordedEntries(plugin).every((e) => e.file !== file)) continue;
      const fixtures = parseFixtureFile(recordedText(buildDir, plugin, file), file);
      assert.ok(fixtures.length > 0, file);
    }
  }
  assert.ok(attempted.every((url) => LIVE_HOSTS.includes(new URL(url).hostname)));
  assert.equal(gitStatus(), before);
});

test('a planted difference is reported and git status stays clean', async () => {
  const before = gitStatus();
  const committedDetails = readFileSync(join(REPO_ROOT, LIBRIVOX.dir, 'details.json'), 'utf8');
  const { result, lines, buildDir } = await run({
    plugins: [LIBRIVOX],
    respond: (_n, url, answer) => {
      if (url !== DETAILS_URL) return answer;
      const json = JSON.parse(answer.body.toString('utf8'));
      json.books[0].title = 'Secret Garden (planted)';
      return { ...answer, body: Buffer.from(JSON.stringify(json)) };
    },
  });
  assert.equal(result.stopped, undefined);
  const planted = result.differences.filter((line) => line.includes('$.books[id=56].title'));
  assert.equal(planted.length, 1, result.differences.join('\n'));
  assert.ok(planted[0].includes('(planted)'), planted[0]);
  assert.ok(planted[0].includes('details.json'), planted[0]);
  assert.ok(lines.some((line) => line.startsWith('DIFF ')), 'the difference is printed');
  assert.equal(gitStatus(), before, 'git status is unchanged');
  assert.equal(readFileSync(join(REPO_ROOT, LIBRIVOX.dir, 'details.json'), 'utf8'), committedDetails, 'the committed fixture is unchanged');
  assert.ok(recordedText(buildDir, LIBRIVOX, 'details.json').includes('(planted)'), 'the recording holds what the service said');
});

test('a 429 stops the run at once, and nothing after it is asked', async () => {
  const { result, hits } = await run({
    plugins: [LIBRIVOX],
    respond: (n, _url, answer) => (n === 3 ? { status: 429, headers: { 'retry-after': ['30'] }, body: Buffer.alloc(0) } : answer),
  });
  assert.match(result.stopped ?? '', /status 429/);
  assert.equal(hits.length, 3, 'the third request is the last one asked');
  assert.equal(result.answered, 2);
  assert.ok(result.notReached > 0);
});

test('requests are one at a time, with a pause before each but the first', async () => {
  const calls = [];
  const { result, peak } = await run({
    plugins: [LIBRIVOX],
    pauseMs: 2000,
    sleep: async (ms) => {
      calls.push(ms);
    },
  });
  assert.equal(result.stopped, undefined);
  assert.equal(calls.length, result.total - 1);
  assert.ok(calls.every((ms) => ms === 2000));
  assert.equal(peak, 1, 'never more than one request in flight');
});

test('an answer over the size limit stops the run', async () => {
  const { result } = await run({ plugins: [LIBRIVOX], maxBytes: 100 });
  assert.match(result.stopped ?? '', /size limit/);
});

test('secrets in an answer never reach a recording', async () => {
  const { result, buildDir } = await run({
    plugins: [LIBRIVOX],
    respond: (_n, url, answer) => {
      if (url === DETAILS_URL) {
        const json = JSON.parse(answer.body.toString('utf8'));
        json.access_token = 'SECRET123';
        json.clip = 'https://archive.org/download/dracula_librivox/clip.mp3?token=SECRET123&sig=SECRET123';
        return { ...answer, headers: { ...answer.headers, 'set-cookie': ['sid=SECRET123; Path=/'] }, body: Buffer.from(JSON.stringify(json)) };
      }
      if (url === DRACULA_302) {
        return { ...answer, headers: { ...answer.headers, location: ['https://dn720001.ca.archive.org/0/items/x.mp3?token=SECRET123&sig=SECRET123'] } };
      }
      return answer;
    },
  });
  assert.equal(result.stopped, undefined);
  for (const file of ['details.json', 'download.json']) {
    const text = recordedText(buildDir, LIBRIVOX, file);
    assert.ok(!text.includes('SECRET123'), `${file} holds no secret`);
    assert.ok(!text.toLowerCase().includes('set-cookie'), `${file} holds no cookie`);
  }
});

test('only the live hosts are asked, and no synthetic or excluded entry is', () => {
  for (const plugin of PLUGINS) {
    const entries = recordedEntries(plugin);
    assert.ok(entries.length > 0, plugin.id);
    for (const entry of entries) {
      assert.equal(entry.method, 'GET', entry.url);
      assert.ok(plugin.hosts.includes(new URL(entry.url).hostname), entry.url);
      assert.ok(!plugin.skipUrls.includes(entry.url), entry.url);
      assert.ok(!plugin.skipFiles.includes(entry.file), entry.file);
    }
    // Every excluded name really is in the committed fixtures, so the list cannot rot silently.
    const committedTexts = readdirSync(join(REPO_ROOT, plugin.dir))
      .filter((f) => f.endsWith('.json'))
      .map((f) => readFileSync(join(REPO_ROOT, plugin.dir, f), 'utf8'));
    for (const url of plugin.skipUrls) {
      assert.ok(committedTexts.some((text) => text.includes(url)), url);
    }
    for (const file of plugin.skipFiles) assert.ok(readdirSync(join(REPO_ROOT, plugin.dir)).includes(file), file);
  }
  const allUrls = PLUGINS.flatMap((p) => recordedEntries(p).map((e) => e.url)).join('\n');
  assert.ok(!allUrls.includes('gutenberg'), 'gutenberg is never asked');
  assert.ok(!allUrls.includes('torbox') && !allUrls.includes('premiumize'), 'the debrid services are never asked');
});

test('a recorded redirect is kept as it is and never followed', () => {
  const entry = recordedEntries(LIBRIVOX).find((e) => e.url === DRACULA_302);
  assert.ok(entry, 'the 302 of the download is recorded');
  assert.equal(entry.committed.response.status, 302);
});

test('the command refuses under CI and with an argument, and asks nothing', () => {
  const env = { ...process.env, CI: '1' };
  const refused = spawnSync(process.execPath, [join(here, '../run.mjs')], { env, encoding: 'utf8' });
  assert.equal(refused.status, 2, refused.stderr);
  assert.match(refused.stderr, /CI environment variable/);
  const withArgument = spawnSync(process.execPath, [join(here, '../run.mjs'), 'extra'], { env: { ...process.env, CI: '' }, encoding: 'utf8' });
  assert.equal(withArgument.status, 2, withArgument.stderr);
});

test('a difference in a status or a header is compared too', () => {
  const committed = { status: 200, headers: { 'content-type': 'application/json' }, body: { json: { a: 1 } } };
  const recorded = { status: 404, headers: { 'content-type': 'text/html' }, body: { json: { a: 1, extra: true } } };
  const diffs = compareAnswer(committed, recorded).map((d) => d.path);
  assert.deepEqual(diffs.sort(), ['header content-type', 'status']);
});

test('a trimmed or reordered list is compared by the name of its entries, not by their place', () => {
  const answer = (files, type = 'application/json') => ({ status: 200, headers: { 'content-type': type }, body: { json: { files } } });
  const committed = answer([{ name: 'a.mp3', size: '1' }, { name: 'b.mp3', size: '2' }], 'application/json; charset=utf-8');
  assert.deepEqual(compareAnswer(committed, answer([{ name: 'cover.jpg', size: '9' }, { name: 'b.mp3', size: '2' }, { name: 'a.mp3', size: '1' }])), []);
  const diffs = compareAnswer(committed, answer([{ name: 'b.mp3', size: '3' }, { name: 'c.mp3', size: '1' }]));
  assert.deepEqual(diffs.map((d) => d.path), ['$.files[name=a.mp3]', '$.files[name=b.mp3].size']);
  assert.deepEqual(compareAnswer(committed, answer([{ name: 'a.mp3', size: '1' }, { name: 'b.mp3', size: '2' }], 'text/html')).map((d) => d.path), ['header content-type']);
});
