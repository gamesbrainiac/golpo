// The fixture files of the mock host's `fetch` (task REF-112).
//
// A fixture directory holds `*.json` files read in name order. Each file is
//
//   { "format": 1,
//     "fixtures": [
//       { "request":  { "method": "POST",
//                       "url": "https://example.org/api?q=1",
//                       "headers": { "content-type": "application/json" },   // optional
//                       "body": { "json": { "id": 1 } } },                   // optional
//         "response": { "status": 200,
//                       "headers": { "content-type": "application/json" },   // optional
//                       "body": { "json": { "ok": true } } } } ] }           // optional
//
// A fixture answers with `response` or, to simulate a failure, with
// `"failure": { "reason": "timeout" }` instead (reasons: FAILURE_REASONS, the
// app's `network` reasons for failures no request rule produces).
//
// Bodies: a string is UTF-8 text; `{ "base64": "..." }` is binary;
// `{ "json": value }` is a JSON value (serialised compactly); a request body
// may also be `{ "form": [["name", "value"], ...] }` (an urlencoded form, matched
// without regard to order). Unknown members anywhere, an unknown `format`, a
// bad method, URL, status or header are errors that name the file and the path.
//
// Matching (see mock-fetch.ts) treats `[REDACTED]` (redact.ts) in a URL part,
// header value or body value as "any value": that is how a fixture recorded
// with secrets removed still matches the request that carries them.
import { createHash } from 'node:crypto';
import { existsSync, mkdirSync, readdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { parseUrlShape, type RequestUrl } from './fetch-url.js';

export const FIXTURE_FORMAT = 1;

/** Failures a fixture can simulate, with the app's `network` reason tokens. */
export const FAILURE_REASONS = ['timeout', 'tls-failed', 'connect-failed', 'dns-failed', 'protocol-error', 'offline'] as const;
export type FailureReason = (typeof FAILURE_REASONS)[number];

export const FIXTURE_METHODS = ['DELETE', 'GET', 'HEAD', 'OPTIONS', 'PATCH', 'POST', 'PUT'] as const;

export type BodySpec = string | { readonly base64: string } | { readonly json: unknown } | { readonly form: readonly (readonly [string, string])[] };

export interface FixtureRequest {
  readonly method: string;
  readonly url: string;
  /** Header names in lower case; each must be present in the request with this value (`[REDACTED]`: any value). */
  readonly headers?: Readonly<Record<string, string>>;
  /** When present the request body must match; when absent it is not looked at. */
  readonly body?: BodySpec;
}

export interface FixtureResponse {
  readonly status: number;
  readonly headers?: Readonly<Record<string, string | readonly string[]>>;
  readonly body?: Exclude<BodySpec, { readonly form: unknown }>;
}

export interface Fixture {
  readonly request: FixtureRequest;
  readonly response?: FixtureResponse;
  readonly failure?: { readonly reason: FailureReason };
  /** The parsed request URL (not part of the file format). */
  readonly target: RequestUrl;
  /** The file it came from, for diagnostics (not part of the file format). */
  readonly source: string;
}

export class FixtureError extends Error {
  override readonly name = 'FixtureError';
}

const TOKEN = /^[!#$%&'*+\-.^_`|~0-9A-Za-z]+$/;

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

/** Validates the members of `object`: all `required` present, nothing outside `required` and `optional`. */
function members(object: unknown, where: string, required: readonly string[], optional: readonly string[]): Record<string, unknown> {
  if (!isRecord(object)) throw new FixtureError(`${where}: expected an object`);
  for (const key of Object.keys(object)) {
    if (!required.includes(key) && !optional.includes(key)) {
      throw new FixtureError(`${where}: unknown field "${key}" (allowed: ${[...required, ...optional].join(', ')})`);
    }
  }
  for (const key of required) {
    if (!(key in object)) throw new FixtureError(`${where}: missing "${key}"`);
  }
  return object;
}

function parseBody(value: unknown, where: string, allowForm: boolean): BodySpec {
  if (typeof value === 'string') return value;
  const forms = allowForm ? ['base64', 'json', 'form'] : ['base64', 'json'];
  if (!isRecord(value) || Object.keys(value).length !== 1) {
    throw new FixtureError(`${where}: a body is a string or an object with exactly one of ${forms.map((f) => `"${f}"`).join(', ')}`);
  }
  const [key] = Object.keys(value) as [string];
  const inner = value[key];
  if (key === 'base64') {
    if (typeof inner !== 'string' || !/^[A-Za-z0-9+/]*={0,2}$/.test(inner) || inner.length % 4 === 1) {
      throw new FixtureError(`${where}.base64: expected standard base64 text`);
    }
    return { base64: inner };
  }
  if (key === 'json') return { json: inner };
  if (key === 'form' && allowForm) {
    if (!Array.isArray(inner)) throw new FixtureError(`${where}.form: expected a list of [name, value] pairs`);
    const pairs = inner.map((pair, i): [string, string] => {
      if (!Array.isArray(pair) || pair.length !== 2 || typeof pair[0] !== 'string' || typeof pair[1] !== 'string') {
        throw new FixtureError(`${where}.form[${i}]: expected [name, value] strings`);
      }
      return [pair[0], pair[1]];
    });
    return { form: pairs };
  }
  throw new FixtureError(`${where}: unknown body form "${key}" (allowed: ${forms.join(', ')})`);
}

function parseFixture(value: unknown, where: string, source: string): Fixture {
  const f = members(value, where, ['request'], ['response', 'failure']);
  if ((f['response'] === undefined) === (f['failure'] === undefined)) {
    throw new FixtureError(`${where}: give exactly one of "response" and "failure"`);
  }
  const r = members(f['request'], `${where}.request`, ['method', 'url'], ['headers', 'body']);
  const method = r['method'];
  if (typeof method !== 'string' || !(FIXTURE_METHODS as readonly string[]).includes(method)) {
    throw new FixtureError(`${where}.request.method: expected one of ${FIXTURE_METHODS.join(', ')} in upper case`);
  }
  const url = r['url'];
  const target = typeof url === 'string' ? parseUrlShape(url) : undefined;
  if (typeof url !== 'string' || target === undefined) {
    throw new FixtureError(`${where}.request.url: expected an https URL with a host name, port 443 or none, and no whitespace or userinfo`);
  }
  let headers: Record<string, string> | undefined;
  if (r['headers'] !== undefined) {
    const h = r['headers'];
    if (!isRecord(h)) throw new FixtureError(`${where}.request.headers: expected an object`);
    headers = {};
    for (const [name, v] of Object.entries(h)) {
      if (!TOKEN.test(name) || name !== name.toLowerCase()) {
        throw new FixtureError(`${where}.request.headers: "${name}" is not a header name in lower case`);
      }
      if (typeof v !== 'string') throw new FixtureError(`${where}.request.headers.${name}: expected a string`);
      headers[name] = v;
    }
  }
  const request: FixtureRequest = {
    method,
    url,
    ...(headers === undefined ? {} : { headers }),
    ...(r['body'] === undefined ? {} : { body: parseBody(r['body'], `${where}.request.body`, true) }),
  };
  if (f['failure'] !== undefined) {
    const x = members(f['failure'], `${where}.failure`, ['reason'], []);
    const reason = x['reason'];
    if (typeof reason !== 'string' || !(FAILURE_REASONS as readonly string[]).includes(reason)) {
      throw new FixtureError(`${where}.failure.reason: expected one of ${FAILURE_REASONS.join(', ')}`);
    }
    return { request, failure: { reason: reason as FailureReason }, target, source };
  }
  const p = members(f['response'], `${where}.response`, ['status'], ['headers', 'body']);
  const status = p['status'];
  if (typeof status !== 'number' || !Number.isInteger(status) || status < 100 || status > 599) {
    throw new FixtureError(`${where}.response.status: expected an integer from 100 to 599`);
  }
  let responseHeaders: Record<string, string | string[]> | undefined;
  if (p['headers'] !== undefined) {
    const h = p['headers'];
    if (!isRecord(h)) throw new FixtureError(`${where}.response.headers: expected an object`);
    responseHeaders = {};
    for (const [name, v] of Object.entries(h)) {
      if (!TOKEN.test(name)) throw new FixtureError(`${where}.response.headers: "${name}" is not a header name`);
      if (typeof v === 'string') responseHeaders[name] = v;
      else if (Array.isArray(v) && v.every((x) => typeof x === 'string')) responseHeaders[name] = v as string[];
      else throw new FixtureError(`${where}.response.headers.${name}: expected a string or a list of strings`);
    }
  }
  const response: FixtureResponse = {
    status,
    ...(responseHeaders === undefined ? {} : { headers: responseHeaders }),
    ...(p['body'] === undefined ? {} : { body: parseBody(p['body'], `${where}.response.body`, false) as FixtureResponse['body'] & object }),
  };
  return { request, response, target, source };
}

/** Parses the text of one fixture file; throws FixtureError naming `source`. */
export function parseFixtureFile(text: string, source: string): Fixture[] {
  let doc: unknown;
  try {
    doc = JSON.parse(text);
  } catch (e) {
    throw new FixtureError(`${source}: not valid JSON (${e instanceof Error ? e.message : 'parse error'})`);
  }
  try {
    if (!isRecord(doc)) throw new FixtureError('expected an object');
    const format = doc['format'];
    if (format !== FIXTURE_FORMAT) {
      throw new FixtureError(
        `unsupported fixture format ${JSON.stringify(format)}: this SDK reads format ${FIXTURE_FORMAT}; update golpo-plugin or record the fixtures again`,
      );
    }
    const file = members(doc, 'file', ['format', 'fixtures'], []);
    const list = file['fixtures'];
    if (!Array.isArray(list)) throw new FixtureError('fixtures: expected a list');
    return list.map((item, i) => parseFixture(item, `fixtures[${i}]`, source));
  } catch (e) {
    if (e instanceof FixtureError) throw new FixtureError(`${source}: ${e.message}`);
    throw e;
  }
}

/** Every fixture of the `*.json` files in `dir`, in file-name then list order. A missing directory holds none. */
export function loadFixtureDir(dir: string): Fixture[] {
  if (!existsSync(dir)) return [];
  const files = readdirSync(dir)
    .filter((f) => f.endsWith('.json'))
    .sort();
  return files.flatMap((f) => parseFixtureFile(readFileSync(join(dir, f), 'utf8'), join(dir, f)));
}

/** The serialisable form of a fixture (without `source`), with a fixed member order. */
function serialisable(f: Fixture): Record<string, unknown> {
  const request: Record<string, unknown> = { method: f.request.method, url: f.request.url };
  if (f.request.headers !== undefined) {
    request['headers'] = Object.fromEntries(Object.entries(f.request.headers).sort(([a], [b]) => (a < b ? -1 : 1)));
  }
  if (f.request.body !== undefined) request['body'] = f.request.body;
  if (f.failure !== undefined) return { request, failure: { reason: f.failure.reason } };
  const response = f.response as FixtureResponse;
  const out: Record<string, unknown> = { status: response.status };
  if (response.headers !== undefined) {
    out['headers'] = Object.fromEntries(Object.entries(response.headers).sort(([a], [b]) => (a < b ? -1 : 1)));
  }
  if (response.body !== undefined) out['body'] = response.body;
  return { request, response: out };
}

/** The file text for `fixtures`: two-space JSON, fixed member order, trailing newline. */
export function formatFixtureFile(fixtures: readonly Fixture[]): string {
  return `${JSON.stringify({ format: FIXTURE_FORMAT, fixtures: fixtures.map(serialisable) }, null, 2)}\n`;
}

/** The file name for the fixtures of one request: `<method>-<host>-<8 hex of a hash of the redacted request>.json`. */
export function fixtureFileName(request: FixtureRequest, host: string): string {
  const hash = createHash('sha256')
    .update(JSON.stringify([request.method, request.url, request.headers ?? null, request.body ?? null]))
    .digest('hex')
    .substring(0, 8);
  return `${request.method.toLowerCase()}-${host.replace(/[^a-z0-9.-]/g, '_')}-${hash}.json`;
}

/** Writes the fixtures of one request to `dir/name` (creating `dir`). */
export function writeFixtureFile(dir: string, name: string, fixtures: readonly Fixture[]): string {
  mkdirSync(dir, { recursive: true });
  const file = join(dir, name);
  writeFileSync(file, formatFixtureFile(fixtures));
  return file;
}
