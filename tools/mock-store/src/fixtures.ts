// Fixtures mode (add-reference-plugins task 6.3, REF-603): the mock store also answers, over TLS, for the
// recorded LibriVox and archive.org host names with the LibriVox plugin's own recorded fixtures
// (`plugins/org.golpo.librivox/fixtures/*.json`, SDK fixture format 1) and short generated MP3s, so the
// LibriVox journey can run with no outside network. DEVELOPMENT ONLY, off unless MOCK_STORE_FIXTURES=1.
//
// What is served, and how it differs from the recordings (documented in the README, "Fixtures mode"):
// - Each recorded `response` answers its request; matching is by host, path and the query as a set of
//   pairs (parameter order does not matter), as in the SDK's MockFetch. The first recorded response for a
//   request answers every time (no sequence state, so a journey is repeatable). A request that has only
//   `failure` entries (simulated offline) is answered by closing the connection without a response.
// - Archive metadata (`archive.org/metadata/<id>`): every `.mp3` file entry with a known size gets the size
//   of the silent MP3 served for it instead of the real file's size (the host checks sizes; real files are
//   megabytes). Entries without a size are left alone, so the "unknown size" case still behaves as recorded.
// - For each such file `archive.org/download/<id>/<file>` answers 302 to the recorded download host
//   `dn720001.ca.archive.org/0/items/<id>/<file>` (the shape of the redirect recorded for Dracula), which
//   serves the MP3 (GET and HEAD, single byte ranges). A recorded 200 `audio/mpeg` with an empty body (the
//   recorded hop target) is served as a generated MP3 too.
// - The MP3s are digital silence generated in memory (src/catalogue/audio.ts), never real recordings.
import { readdirSync, readFileSync } from 'node:fs';
import type { IncomingMessage, ServerResponse } from 'node:http';
import { join } from 'node:path';
import { AUDIO_MIME_TYPE, generateMp3 } from './catalogue/audio.ts';
import { parseByteRange } from './content/range.ts';
import { HttpError, errorBody } from './http/errors.ts';
import { sendJson } from './http/json.ts';

/**
 * The host names fixtures mode answers for, exact names only. test/fixtures-mode.test.ts keeps this equal to the
 * DNS responder's fixture names (dns/responder.ts), `devFixtureHosts` in
 * packages/golpo_plugin_host/lib/src/services/dev_hosts.dart and FIXTURE_NAMES in tools/ci/ios-sim-trust.sh.
 * (Defined here, not imported from dns/, because the container image holds only src/.)
 */
export const FIXTURE_HOSTS: readonly string[] = ['librivox.org', 'archive.org', 'dn720001.ca.archive.org'];

/** The recorded archive download host the generated redirects point to (it is on the list). */
export const FIXTURE_AUDIO_HOST = 'dn720001.ca.archive.org';

/** Length of each generated MP3: 5 s of 64 kbps mono silence, about 40 KB. */
export const FIXTURE_AUDIO_SECONDS = 5;

/** Response headers taken from a recording; every other header is dropped (the fixtures keep no more). */
const KEPT_HEADERS = ['content-type', 'location', 'retry-after'] as const;

export function isFixtureHost(name: string): boolean {
  return FIXTURE_HOSTS.includes(name.toLowerCase());
}

export interface FixtureAnswer {
  readonly status: number;
  readonly headers: Readonly<Record<string, string>>;
  readonly body: Buffer;
  /** True for a generated MP3: served with byte ranges. */
  readonly audio: boolean;
}

/** A request with only `failure` entries: answered by closing the connection. */
export const FAILURE = 'failure' as const;

export class FixtureSet {
  readonly #answers = new Map<string, FixtureAnswer | typeof FAILURE>();

  /** Number of distinct requests answered (responses and failures). */
  get size(): number {
    return this.#answers.size;
  }

  /** The answer for `url` (an https URL on a fixture host), or undefined when nothing was recorded. */
  lookup(url: URL): FixtureAnswer | typeof FAILURE | undefined {
    return this.#answers.get(requestKey(url));
  }

  /** The request keys, sorted (tests and the startup line). */
  keys(): string[] {
    return [...this.#answers.keys()].sort();
  }

  /** Adds `answer` unless the request already has a response (the first recorded response wins). */
  add(url: URL, answer: FixtureAnswer | typeof FAILURE): void {
    const key = requestKey(url);
    const existing = this.#answers.get(key);
    if (existing === undefined || (existing === FAILURE && answer !== FAILURE)) this.#answers.set(key, answer);
  }
}

/** `host/path?query` with the query pairs sorted, so parameter order does not matter. */
export function requestKey(url: URL): string {
  const pairs = [...url.searchParams].sort(([a, x], [b, y]) => (a === b ? (x < y ? -1 : x > y ? 1 : 0) : a < b ? -1 : 1));
  const query = new URLSearchParams(pairs).toString();
  return `${url.hostname.toLowerCase()}${url.pathname}${query ? `?${query}` : ''}`;
}

function fail(file: string, where: string, message: string): never {
  throw new Error(`fixtures: ${file} ${where}: ${message}`);
}

function isObject(v: unknown): v is Record<string, unknown> {
  return typeof v === 'object' && v !== null && !Array.isArray(v);
}

function bodyBytes(file: string, where: string, body: unknown): Buffer {
  if (body === undefined) return Buffer.alloc(0);
  if (typeof body === 'string') return Buffer.from(body, 'utf8');
  if (isObject(body) && typeof body['base64'] === 'string') return Buffer.from(body['base64'], 'base64');
  if (isObject(body) && 'json' in body) return Buffer.from(JSON.stringify(body['json']), 'utf8');
  return fail(file, where, 'body must be a string, { base64 } or { json }');
}

/** A request URL of a fixture: https on a fixture host, default port, no credentials. */
function fixtureUrl(file: string, where: string, value: unknown): URL {
  if (typeof value !== 'string') return fail(file, where, 'url must be a string');
  let url: URL;
  try {
    url = new URL(value);
  } catch {
    return fail(file, where, 'url is not a URL');
  }
  if (url.protocol !== 'https:' || url.port !== '' || url.username !== '' || url.password !== '') {
    return fail(file, where, 'url must be https on the default port with no credentials');
  }
  if (!isFixtureHost(url.hostname)) return fail(file, where, `host ${url.hostname} is not a fixture host`);
  return url;
}

function mp3For(identifier: string, name: string): Buffer {
  return generateMp3('standard', FIXTURE_AUDIO_SECONDS, `${identifier}/${name} (Golpo fixture, silent)`);
}

const audioAnswer = (body: Buffer): FixtureAnswer => ({ status: 200, headers: { 'content-type': AUDIO_MIME_TYPE }, body, audio: true });

/**
 * For archive metadata: replaces each known `.mp3` size with the generated file's size and registers the
 * download redirect and the audio for it. Returns the rewritten JSON value.
 */
function rewriteMetadata(identifier: string, json: unknown, add: (url: URL, answer: FixtureAnswer) => void): unknown {
  if (!isObject(json) || !Array.isArray(json['files'])) return json;
  const files = json['files'].map((entry: unknown) => {
    if (!isObject(entry) || typeof entry['name'] !== 'string' || !/\.mp3$/i.test(entry['name'])) return entry;
    const raw = entry['size'];
    const known = typeof raw === 'number' ? raw >= 1 : typeof raw === 'string' && /^[1-9][0-9]{0,14}$/.test(raw);
    if (!known) return entry;
    const name = entry['name'];
    const mp3 = mp3For(identifier, name);
    const path = `${encodeURIComponent(identifier)}/${encodeURIComponent(name)}`;
    const hop = new URL(`https://${FIXTURE_AUDIO_HOST}/0/items/${path}`);
    add(new URL(`https://archive.org/download/${path}`), {
      status: 302,
      headers: { location: hop.href },
      body: Buffer.alloc(0),
      audio: false,
    });
    add(hop, audioAnswer(mp3));
    return { ...entry, size: typeof raw === 'number' ? mp3.length : String(mp3.length) };
  });
  return { ...json, files };
}

/**
 * Loads every `*.json` file directly in `dir` (not subfolders: the debrid fixtures are for other hosts),
 * in name order. Throws, naming the file, on anything that is not a GET of an https URL on a fixture host.
 */
export function loadFixtures(dir: string): FixtureSet {
  let names: string[];
  try {
    names = readdirSync(dir, { withFileTypes: true })
      .filter((e) => e.isFile() && e.name.endsWith('.json'))
      .map((e) => e.name)
      .sort();
  } catch (e) {
    const reason = e instanceof Error && 'code' in e ? String(e.code) : 'unreadable';
    throw new Error(`fixtures: cannot read the fixtures folder ${dir} (${reason}); set MOCK_STORE_FIXTURES_DIR`);
  }
  if (names.length === 0) throw new Error(`fixtures: no *.json fixture files in ${dir}`);
  const set = new FixtureSet();
  // Generated answers (redirects, audio) are added after the recordings, so a recorded answer wins.
  const generated: [URL, FixtureAnswer][] = [];
  for (const file of names) {
    let doc: unknown;
    try {
      doc = JSON.parse(readFileSync(join(dir, file), 'utf8'));
    } catch {
      fail(file, '', 'is not valid JSON');
    }
    if (!isObject(doc) || doc['format'] !== 1 || !Array.isArray(doc['fixtures'])) fail(file, '', 'is not fixture format 1');
    doc['fixtures'].forEach((fixture: unknown, i: number) => {
      const where = `fixtures[${i}]`;
      if (!isObject(fixture) || !isObject(fixture['request'])) fail(file, where, 'needs a request');
      const request = fixture['request'];
      if ((request['method'] ?? 'GET') !== 'GET') fail(file, where, 'only GET requests are served');
      const url = fixtureUrl(file, `${where}.request`, request['url']);
      if ('failure' in fixture) {
        set.add(url, FAILURE);
        return;
      }
      const response = fixture['response'];
      if (!isObject(response) || !Number.isInteger(response['status'])) fail(file, where, 'needs a response with a status');
      const status = response['status'] as number;
      if (status < 200 || status > 599) fail(file, where, 'status out of range');
      const headers: Record<string, string> = {};
      const recorded = isObject(response['headers']) ? response['headers'] : {};
      for (const name of KEPT_HEADERS) {
        const v = recorded[name];
        if (typeof v === 'string') headers[name] = v;
      }
      const metadata = /^\/metadata\/([^/]+)$/.exec(url.pathname);
      const body = response['body'];
      if (url.hostname === 'archive.org' && metadata && status === 200 && isObject(body) && 'json' in body) {
        const identifier = decodeURIComponent(metadata[1] as string);
        const rewritten = rewriteMetadata(identifier, body['json'], (u, a) => generated.push([u, a]));
        set.add(url, { status, headers, body: Buffer.from(JSON.stringify(rewritten), 'utf8'), audio: false });
        return;
      }
      const bytes = bodyBytes(file, `${where}.response.body`, body);
      if (status === 200 && headers['content-type'] === AUDIO_MIME_TYPE && bytes.length === 0) {
        const parts = url.pathname.split('/');
        set.add(url, audioAnswer(mp3For(decodeURIComponent(parts.at(-2) ?? ''), decodeURIComponent(parts.at(-1) ?? ''))));
        return;
      }
      set.add(url, { status, headers, body: bytes, audio: false });
    });
  }
  for (const [u, a] of generated) set.add(u, a);
  return set;
}

/**
 * Answers one request for fixture host `host` (already checked to be the TLS server name too). GET and HEAD
 * only. Throws HttpError for the caller to send.
 */
export function serveFixture(set: FixtureSet, req: IncomingMessage, res: ServerResponse, host: string): void {
  const method = req.method ?? 'GET';
  if (method !== 'GET' && method !== 'HEAD') {
    throw new HttpError(405, 'method-not-allowed', 'fixtures mode serves GET and HEAD only', { allow: 'GET, HEAD' });
  }
  const url = new URL(req.url ?? '/', `https://${host}`);
  const answer = set.lookup(url);
  if (answer === undefined) {
    sendJson(res, 404, errorBody('not-found', 'no recorded fixture for this request'));
    return;
  }
  if (answer === FAILURE) {
    req.socket.destroy();
    return;
  }
  const head = method === 'HEAD';
  if (answer.audio) {
    const size = answer.body.length;
    const range = parseByteRange(req.headers['range'], size);
    const common = { ...answer.headers, 'accept-ranges': 'bytes', 'cache-control': 'no-store' };
    if (range === null) {
      res.writeHead(200, { ...common, 'content-length': size });
      res.end(head ? undefined : answer.body);
    } else {
      const part = answer.body.subarray(range.start, range.end + 1);
      res.writeHead(206, { ...common, 'content-length': part.length, 'content-range': `bytes ${range.start}-${range.end}/${size}` });
      res.end(head ? undefined : part);
    }
    return;
  }
  res.writeHead(answer.status, { ...answer.headers, 'content-length': answer.body.length, 'cache-control': 'no-store' });
  res.end(head ? undefined : answer.body);
}
