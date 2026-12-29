#!/usr/bin/env node
// `make record-fixtures` (add-reference-plugins task 6.8; plugins/*/fixtures/README.md, "Re-recording").
// Re-records the recorded fixtures of the first-party plugins org.golpo.librivox and org.golpo.openlibrary from the
// real services, writes them below build/record-fixtures/, prints what differs from the committed fixtures and
// changes nothing else. Run by the lead on the developer's machine before a release; never by CI, never in make check.
//
// What is asked, and what is not:
// - The request list is the committed fixtures themselves: every recorded GET answer, one request each, the same URL.
//   The synthetic and hand-built entries are left out (PLUGINS below, with the reason for each).
// - Only librivox.org, archive.org and openlibrary.org are asked, over https, on port 443, with no credentials.
//   Anything else is refused before a request is made.
// - NOT recorded, by design: org.golpo.gutenberg (no tool ever fetches gutenberg.org) and the debrid services
//   (TorBox and Premiumize): their answers hold personal data and keys.
// - One request at a time, PAUSE_MS between two requests. No redirect is followed (a 302 is recorded as it is).
//   The run stops at the first 429, 403 or 451 (a block), at an answer over MAX_BYTES, or at a failed request.
// - Only the content-type, location and retry-after headers are kept. Secret-named fields are redacted with the
//   SDK's Redactor before anything is written, and no request carries a cookie or a credential.
// - Differences are printed; they do not change the exit status. The fixtures in plugins/ are never written.
//
// Recordings are written in the SDK fixture format (`format: 1`, `fixtures: [...]`, the same as
// packages/plugin_sdk/src/harness/fixtures.ts reads), one file per committed file, under the same name.
//
// Needs the SDK build: `npm --prefix packages/plugin_sdk run build` (make check does it when stale).
//
// Usage: node tools/record-fixtures/run.mjs        (make record-fixtures; takes no arguments)
// Exit:  0 every recorded request answered (differences are printed), 1 the run stopped early,
//        2 refused (the CI environment variable is set, or an argument was given).
import { mkdirSync, readdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
export const REPO_ROOT = resolve(here, '../..');
const SDK_HARNESS = join(REPO_ROOT, 'packages/plugin_sdk/dist/harness');

export const PAUSE_MS = 2000;
export const MAX_BYTES = 1024 * 1024;
const DEADLINE_MS = 20000;
const FIXTURE_FORMAT = 1;
const STOP_STATUS = new Set([403, 429, 451]);
const KEPT_HEADERS = new Set(['content-type', 'location', 'retry-after']);
const COMPARED_HEADERS = ['content-type', 'location', 'retry-after'];

/**
 * The first-party plugins whose fixtures are re-recorded. `skipFiles` and `skipUrls` are the entries no real service
 * answers (fixtures/README.md): hand-built or synthetic records, which stay as they are.
 */
export const PLUGINS = [
  {
    id: 'org.golpo.librivox',
    dir: 'plugins/org.golpo.librivox/fixtures',
    hosts: ['librivox.org', 'archive.org'],
    skipFiles: ['malformed.json', 'offline.json', 'paged.json', 'search-archive.json'],
    skipUrls: [
      'https://librivox.org/api/feed/audiobooks?format=json&extended=1&id=10001',
      'https://librivox.org/api/feed/audiobooks?format=json&extended=1&id=10002',
      'https://archive.org/metadata/secret_garden_nosize_librivox',
      'https://archive.org/metadata/secret_garden_missing_librivox',
    ],
  },
  {
    id: 'org.golpo.openlibrary',
    dir: 'plugins/org.golpo.openlibrary/fixtures',
    hosts: ['openlibrary.org'],
    skipFiles: ['synthetic-cached.json', 'synthetic-errors.json', 'synthetic-isbn.json', 'synthetic-search.json'],
    skipUrls: [],
  },
];

/** Printed at the start of every run: what is never asked, and why. */
export const NOT_RECORDED = [
  'not recorded: org.golpo.gutenberg (no tool fetches gutenberg.org)',
  'not recorded: the debrid services TorBox and Premiumize (their answers hold personal data and keys)',
];

/** The committed recorded answers of one plugin that the command asks again: [{ file, url, committed }] in file order. */
export function recordedEntries(plugin, repo = REPO_ROOT) {
  const dir = join(repo, plugin.dir);
  const entries = [];
  for (const file of readdirSync(dir).filter((name) => name.endsWith('.json')).sort()) {
    if (plugin.skipFiles.includes(file)) continue;
    const doc = JSON.parse(readFileSync(join(dir, file), 'utf8'));
    for (const fixture of doc.fixtures) {
      if (fixture.failure !== undefined || fixture.response === undefined) continue; // an offline failure is no answer
      const url = fixture.request.url;
      if (!plugin.hosts.includes(new URL(url).hostname) || plugin.skipUrls.includes(url)) continue;
      entries.push({ file, url, method: fixture.request.method, committed: fixture });
    }
  }
  return entries;
}

/** Refuses any request that is not an https GET to a live host on port 443 without credentials or secret-named parameters. */
function assertAskable(url, plugin, isSecretName) {
  const u = new URL(url);
  if (u.protocol !== 'https:' || !plugin.hosts.includes(u.hostname) || (u.port !== '' && u.port !== '443')) {
    throw new Error(`refused to ask ${u.protocol}//${u.hostname} (not a live host of ${plugin.id})`);
  }
  if (u.username !== '' || u.password !== '') throw new Error('refused: the request carries credentials');
  for (const name of u.searchParams.keys()) {
    if (isSecretName(name, true)) throw new Error('refused: a request parameter looks like a secret');
  }
}

/** The request URL with secret-named query values redacted; the request keeps only what the catalogue needs. */
function redactUrl(text, redactor, redactQuery) {
  try {
    const u = new URL(text);
    const query = u.search === '' ? '' : `?${redactQuery(u.search.slice(1), redactor)}`;
    return `${u.origin}${u.pathname}${query}`;
  } catch {
    return redactor.scrub(text);
  }
}

/** JSON values with the secrets removed: an absolute URL string loses its secret-named query values, every other string is scrubbed. */
function redactStrings(value, redactor, redactQuery) {
  if (typeof value === 'string') return /^https?:\/\//i.test(value) ? redactUrl(value, redactor, redactQuery) : redactor.scrub(value);
  if (Array.isArray(value)) return value.map((item) => redactStrings(item, redactor, redactQuery));
  if (value !== null && typeof value === 'object') {
    return Object.fromEntries(Object.entries(value).map(([k, v]) => [redactor.scrub(k), redactStrings(v, redactor, redactQuery)]));
  }
  return value;
}

/** One recorded answer in the fixture format, with secrets removed. */
function toFixture(entry, response, redactor, redactQuery) {
  const headers = {};
  for (const [name, values] of Object.entries(response.headers)) {
    const lower = name.toLowerCase();
    if (!KEPT_HEADERS.has(lower)) continue;
    const value = Array.isArray(values) ? String(values[0]) : String(values);
    headers[lower] = lower === 'location' ? redactUrl(value, redactor, redactQuery) : redactor.scrub(value);
  }
  let body;
  if (response.body.length > 0) {
    let text;
    try {
      text = new TextDecoder('utf-8', { fatal: true, ignoreBOM: true }).decode(response.body);
    } catch {
      text = undefined;
    }
    if (text === undefined) {
      body = { base64: Buffer.from(response.body).toString('base64') };
    } else {
      let parsed;
      let isJson = false;
      if (/json/i.test(headers['content-type'] ?? '') || /^\s*[{[]/.test(text)) {
        try {
          parsed = JSON.parse(text);
          isJson = true;
        } catch {
          isJson = false;
        }
      }
      body = isJson ? { json: redactStrings(redactor.redactJson(parsed), redactor, redactQuery) } : redactor.scrub(text);
    }
  }
  return {
    request: { method: 'GET', url: redactUrl(entry.url, redactor, redactQuery) },
    response: {
      status: response.status,
      ...(Object.keys(headers).length === 0 ? {} : { headers }),
      ...(body === undefined ? {} : { body }),
    },
  };
}

function bodyValue(response, contentType) {
  const body = response.body;
  if (body === undefined) return undefined;
  if (typeof body === 'string') {
    if (/json/i.test(contentType ?? '')) {
      try {
        return JSON.parse(body);
      } catch {
        return body;
      }
    }
    return body;
  }
  if ('json' in body) return body.json;
  return body;
}

function show(value) {
  if (value === undefined) return 'absent';
  const text = JSON.stringify(value) ?? String(value);
  return text.length > 100 ? `${text.slice(0, 97)}...` : text;
}

/** The field that names an entry of a list (a file, a book, a work), or undefined. */
function identityOf(item) {
  if (item === null || typeof item !== 'object' || Array.isArray(item)) return undefined;
  return ['id', 'key', 'name', 'identifier', 'call_number'].find((k) => typeof item[k] === 'string' || typeof item[k] === 'number');
}

/** Every place where the recorded value is not what the committed one says. A committed field the recording lacks is a difference; a field only the recording has is not (the committed files are trimmed). */
function subsetDiffs(committed, recorded, path, out) {
  if (Array.isArray(committed)) {
    if (!Array.isArray(recorded)) return out.push({ path, committed, recorded });
    if (recorded.length < committed.length) out.push({ path: `${path} (length)`, committed: committed.length, recorded: recorded.length });
    if (committed.length > 0 && committed.every((item) => item === null || typeof item !== 'object')) {
      // A list of plain values (languages, ISBNs): only a value that is gone counts, not its place.
      const gone = committed.filter((item) => !recorded.includes(item));
      if (gone.length > 0) out.push({ path: `${path} (missing values)`, committed: gone, recorded: undefined });
      return out;
    }
    committed.forEach((item, i) => {
      const key = identityOf(item);
      if (key === undefined) {
        if (i < recorded.length) subsetDiffs(item, recorded[i], `${path}[${i}]`, out);
        return;
      }
      // The committed lists are trimmed and a service may answer in another order: an entry is found by its identity.
      const found = recorded.find((r) => r !== null && typeof r === 'object' && r[key] === item[key]);
      const at = `${path}[${key}=${item[key]}]`;
      if (found === undefined) out.push({ path: at, committed: item, recorded: undefined });
      else subsetDiffs(item, found, at, out);
    });
    return out;
  }
  if (committed !== null && typeof committed === 'object') {
    if (recorded === null || typeof recorded !== 'object' || Array.isArray(recorded)) return out.push({ path, committed, recorded });
    for (const key of Object.keys(committed)) {
      if (!(key in recorded)) out.push({ path: `${path}.${key}`, committed: committed[key], recorded: undefined });
      else subsetDiffs(committed[key], recorded[key], `${path}.${key}`, out);
    }
    return out;
  }
  if (committed !== recorded) out.push({ path, committed, recorded });
  return out;
}

const mimeType = (value) => String(value).split(';')[0].trim().toLowerCase();

/** The differences of one recorded answer from its committed one: [{ path, committed, recorded }]. */
export function compareAnswer(committedResponse, recordedResponse) {
  const out = [];
  if (committedResponse.status !== recordedResponse.status) {
    out.push({ path: 'status', committed: committedResponse.status, recorded: recordedResponse.status });
  }
  for (const name of COMPARED_HEADERS) {
    const c = committedResponse.headers?.[name];
    if (c === undefined) continue;
    const cValue = Array.isArray(c) ? c[0] : c;
    const r = recordedResponse.headers?.[name];
    const rValue = Array.isArray(r) ? r[0] : r;
    // `application/json` and `application/json; charset=utf-8` are read the same way: only the type counts.
    const same = name === 'content-type' ? mimeType(cValue) === mimeType(rValue) : cValue === rValue;
    if (!same) out.push({ path: `header ${name}`, committed: cValue, recorded: rValue });
  }
  const contentType = recordedResponse.headers?.['content-type'] ?? committedResponse.headers?.['content-type'];
  const c = bodyValue(committedResponse, Array.isArray(contentType) ? contentType[0] : contentType);
  const r = bodyValue(recordedResponse, Array.isArray(contentType) ? contentType[0] : contentType);
  if (c !== null && typeof c === 'object' && r !== null && typeof r === 'object') subsetDiffs(c, r, '$', out);
  else if (JSON.stringify(c) !== JSON.stringify(r)) out.push({ path: 'body', committed: c, recorded: r });
  return out;
}

class Stop extends Error {}

async function loadSdk() {
  try {
    const [fetchModule, redact, vetted] = await Promise.all([
      import(pathToFileURL(join(SDK_HARNESS, 'fixtures.js')).href),
      import(pathToFileURL(join(SDK_HARNESS, 'redact.js')).href),
      import(pathToFileURL(join(SDK_HARNESS, 'vetted-transport.js')).href),
    ]);
    return { ...redact, ...vetted, FIXTURE_FORMAT: fetchModule.FIXTURE_FORMAT };
  } catch (error) {
    throw new Error(`the SDK build is missing (${error.code ?? error.message}); run: npm --prefix packages/plugin_sdk run build`);
  }
}

/**
 * Re-records every plugin in `plugins` through `transport` (default: the app's vetted transport, the real network).
 * Writes to `<buildDir>/record-fixtures` only. Returns { answered, total, differences: [line], stopped, notReached }.
 */
export async function record({
  buildDir,
  transport,
  sleep = (ms) => new Promise((done) => setTimeout(done, ms)),
  pauseMs = PAUSE_MS,
  maxBytes = MAX_BYTES,
  plugins = PLUGINS,
  repo = REPO_ROOT,
  out = (line) => process.stdout.write(`${line}\n`),
} = {}) {
  const sdk = await loadSdk();
  const ask = transport ?? sdk.vettedTransport();
  const outRoot = join(buildDir, 'record-fixtures');
  rmSync(outRoot, { recursive: true, force: true });
  for (const line of NOT_RECORDED) out(line);

  const total = plugins.reduce((sum, plugin) => sum + recordedEntries(plugin, repo).length, 0);
  const differences = [];
  let answered = 0;
  let stopped;
  let asked = 0;

  for (const plugin of plugins) {
    const entries = recordedEntries(plugin, repo);
    const recordedByFile = new Map();
    const redactor = new sdk.Redactor([]);
    out(`${plugin.id}: ${entries.length} recorded request(s)`);
    for (const entry of entries) {
      if (asked > 0) await sleep(pauseMs);
      asked += 1;
      let response;
      try {
        assertAskable(entry.url, plugin, sdk.isSecretName);
        response = await ask(
          { method: 'GET', url: entry.url, headers: { 'user-agent': 'record-fixtures/1 (plugin fixture check)' }, body: undefined },
          { maxBytes, deadlineMs: DEADLINE_MS },
        );
        if (response.body.length > maxBytes) throw new Stop(`an answer over the size limit of ${maxBytes} bytes`);
        if (STOP_STATUS.has(response.status)) throw new Stop(`status ${response.status} (a block or rate limit)`);
      } catch (error) {
        const reason = error instanceof Error ? error.message : String(error);
        stopped = `${entry.url}: ${reason}`;
        out(`STOPPED at ${plugin.id} ${entry.file} GET ${entry.url}: ${reason}`);
        break;
      }
      answered += 1;
      out(`  GET ${entry.url} -> ${response.status} (${response.body.length} bytes)`);
      const fixture = toFixture(entry, response, redactor, sdk.redactQuery);
      const list = recordedByFile.get(entry.file) ?? [];
      list.push({ fixture, committed: entry.committed });
      recordedByFile.set(entry.file, list);
    }

    // What was answered is written and compared even when the run stopped here.
    if (recordedByFile.size > 0) mkdirSync(join(outRoot, plugin.id), { recursive: true });
    for (const [file, list] of recordedByFile) {
      const target = join(outRoot, plugin.id, file);
      writeFileSync(target, `${JSON.stringify({ format: FIXTURE_FORMAT, fixtures: list.map((x) => x.fixture) }, null, 2)}\n`);
      for (const { fixture, committed } of list) {
        for (const diff of compareAnswer(committed.response, fixture.response)) {
          differences.push(
            `DIFF ${plugin.id} ${file} GET ${fixture.request.url}: ${diff.path}: committed ${show(diff.committed)}, recorded ${show(diff.recorded)}`,
          );
        }
      }
    }
    if (stopped !== undefined) break;
  }

  const notReached = total - answered;
  for (const line of differences) out(line);
  out(differences.length === 0 ? 'no differences from the committed fixtures' : `${differences.length} difference(s) from the committed fixtures`);
  if (stopped !== undefined) out(`run stopped after ${answered} of ${total} request(s); ${notReached} not asked`);
  out(`written: ${outRoot} (nothing else changed)`);
  return { answered, total, differences, stopped, notReached };
}

/** The command: refused under CI and with arguments; otherwise records into <repo>/build. Returns the exit status. */
export async function main(argv = process.argv.slice(2), env = process.env) {
  if (env.CI !== undefined && env.CI !== '') {
    process.stderr.write('record-fixtures: refused: the CI environment variable is set. Re-recording runs on a developer machine only.\n');
    return 2;
  }
  if (argv.length > 0) {
    process.stderr.write('usage: node tools/record-fixtures/run.mjs   (no arguments; make record-fixtures)\n');
    return 2;
  }
  const result = await record({ buildDir: join(REPO_ROOT, 'build') });
  return result.stopped === undefined ? 0 : 1;
}

if (process.argv[1] !== undefined && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  process.exitCode = await main();
}
