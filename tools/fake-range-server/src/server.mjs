// Golpo fake range server (task SRD-301): a plain HTTP file server for the download engine tests.
// Files are virtual (see content.mjs); everything the engine must survive is switched on by query parameters
// on the file URL or through the small control endpoint under /_control/. README.md documents both.
import { createServer } from 'node:http';
import { once } from 'node:events';
import { setTimeout as sleep } from 'node:timers/promises';
import { slice, sha256Of } from './content.mjs';
import { parseRange } from './range.mjs';

export const DEFAULT_SIZE = 1024 * 1024;
const LOG_LIMIT = 500;
const BASE_DATE_MS = Date.UTC(2026, 0, 1);
const DAY_MS = 86_400_000;
const CHUNK = 64 * 1024;
const THROTTLE_TICK_MS = 100;
const REDIRECT_STATUSES = new Set([301, 302, 303, 307, 308]);

class HttpError extends Error {
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}

function intParam(params, name, fallback) {
  const raw = params.get(name);
  if (raw === null || raw === '') return fallback;
  const n = Number(raw);
  if (!Number.isInteger(n)) throw new HttpError(400, `${name} must be an integer`);
  return n;
}

/**
 * Creates the server (not listening yet). The returned node:http Server has a `fake` property holding the
 * mutable state (hit counters, validator generations and the request log).
 */
export function createFakeRangeServer() {
  const state = { hits: new Map(), generations: new Map(), log: [], sequence: 0 };

  const server = createServer((req, res) => {
    handle(state, req, res).catch((error) => {
      if (res.headersSent) {
        res.destroy();
        return;
      }
      const status = error instanceof HttpError ? error.status : 500;
      res.writeHead(status, { 'Content-Type': 'text/plain' }).end(`${error.message}\n`);
    });
  });
  server.fake = state;
  return server;
}

/** Listens and resolves with {server, host, port, url}. Binds to 127.0.0.1 unless a host is given. */
export async function startFakeRangeServer({ host = '127.0.0.1', port = 0 } = {}) {
  const server = createFakeRangeServer();
  server.listen(port, host);
  await once(server, 'listening');
  const address = server.address();
  const shownHost = host === '0.0.0.0' ? '127.0.0.1' : host;
  return { server, host, port: address.port, url: `http://${shownHost}:${address.port}` };
}

async function handle(state, req, res) {
  const url = new URL(req.url ?? '/', 'http://fake.invalid');
  if (url.pathname === '/healthz') return json(res, 200, { status: 'ok' });
  if (url.pathname.startsWith('/_control/')) return control(state, req, res, url);
  if (url.pathname.startsWith('/files/')) {
    if (req.method !== 'GET' && req.method !== 'HEAD') throw new HttpError(405, 'only GET and HEAD');
    return file(state, req, res, url);
  }
  throw new HttpError(404, 'not found');
}

function json(res, status, body) {
  const text = JSON.stringify(body);
  res.writeHead(status, { 'Content-Type': 'application/json', 'Content-Length': Buffer.byteLength(text) });
  res.end(text);
}

// ---------------------------------------------------------------- control endpoint

function control(state, req, res, url) {
  const action = url.pathname.slice('/_control/'.length);
  if (action === 'state' && req.method === 'GET') {
    return json(res, 200, {
      requests: state.log.length,
      generations: Object.fromEntries(state.generations),
      hits: Object.fromEntries(state.hits),
    });
  }
  if (action === 'requests' && req.method === 'GET') return json(res, 200, state.log);
  if (action === 'reset' && req.method === 'POST') {
    state.hits.clear();
    state.generations.clear();
    state.log.length = 0;
    return json(res, 200, { status: 'reset' });
  }
  if (action === 'bump' && req.method === 'POST') {
    const path = url.searchParams.get('path') ?? '*';
    state.generations.set(path, (state.generations.get(path) ?? 0) + 1);
    return json(res, 200, { path, generation: state.generations.get(path) });
  }
  if (action === 'sha256' && req.method === 'GET') {
    const size = intParam(url.searchParams, 'size', DEFAULT_SIZE);
    const seed = intParam(url.searchParams, 'seed', 0);
    return json(res, 200, { size, seed, sha256: sha256Of(size, seed) });
  }
  throw new HttpError(404, 'unknown control action');
}

// ---------------------------------------------------------------- files

function validators(state, path, params, size) {
  const generation = (state.generations.get(path) ?? 0) + (state.generations.get('*') ?? 0);
  const mode = params.get('validators') ?? 'both';
  const name = path.slice('/files/'.length);
  return {
    etag: mode === 'both' || mode === 'etag' ? (params.get('etag') ?? `"${name}-${size}-g${generation}"`) : null,
    lastModified:
      mode === 'both' || mode === 'last-modified' ? new Date(BASE_DATE_MS + generation * DAY_MS).toUTCString() : null,
  };
}

// True when the If-Range value still matches the current validators (so the range may be honoured).
function ifRangeHolds(value, v) {
  if (value === undefined) return true;
  if (value.startsWith('"')) return v.etag !== null && value === v.etag;
  if (value.startsWith('W/')) return false;
  return v.lastModified !== null && value === v.lastModified;
}

function redirectStatus(params) {
  const s = intParam(params, 'redirectStatus', 302);
  if (!REDIRECT_STATUSES.has(s)) throw new HttpError(400, 'redirectStatus must be 301, 302, 303, 307 or 308');
  return s;
}

async function file(state, req, res, url) {
  const params = url.searchParams;
  const path = url.pathname;
  const size = intParam(params, 'size', DEFAULT_SIZE);
  const seed = intParam(params, 'seed', 0);
  if (size < 0) throw new HttpError(400, 'size must not be negative');

  const key = `${path}?${[...params]
    .filter(([k]) => k !== 'times')
    .map(([k, v]) => `${k}=${v}`)
    .sort()
    .join('&')}`;
  const hit = (state.hits.get(key) ?? 0) + 1;
  state.hits.set(key, hit);
  const faulty = hit <= intParam(params, 'times', Number.POSITIVE_INFINITY);

  const entry = {
    n: ++state.sequence,
    method: req.method,
    url: req.url,
    range: req.headers.range ?? null,
    ifRange: req.headers['if-range'] ?? null,
    authorization: req.headers.authorization ?? null,
    hit,
    status: null,
  };
  state.log.push(entry);
  if (state.log.length > LOG_LIMIT) state.log.shift();

  const reply = (status, headers, body) => {
    entry.status = status;
    res.writeHead(status, headers);
    res.end(body);
  };

  // Redirects: `redirect=<location>`, or `hops=N` bounces through this same path N times before serving.
  const hops = intParam(params, 'hops', 0);
  if (faulty && hops > 0) {
    const next = new URL(url);
    next.searchParams.set('hops', String(hops - 1));
    return reply(redirectStatus(params), { Location: next.pathname + next.search, 'Content-Length': 0 });
  }
  const redirect = params.get('redirect');
  if (faulty && redirect) return reply(redirectStatus(params), { Location: redirect, 'Content-Length': 0 });

  // Status faults: `status=503`, `status=429&retryAfter=7` and so on.
  const status = intParam(params, 'status', 0);
  if (faulty && status >= 400) {
    const body = `fault ${status}\n`;
    const headers = { 'Content-Type': 'text/plain', 'Content-Length': Buffer.byteLength(body) };
    if (params.has('retryAfter')) headers['Retry-After'] = params.get('retryAfter');
    return reply(status, headers, body);
  }

  const v = validators(state, path, params, size);
  const base = { 'Accept-Ranges': 'bytes', 'Content-Type': 'application/octet-stream' };
  if (v.etag) base.ETag = v.etag;
  if (v.lastModified) base['Last-Modified'] = v.lastModified;

  const honourRange = !(faulty && params.get('ignoreRange') === '1') && ifRangeHolds(req.headers['if-range'], v);
  const range = honourRange ? parseRange(req.headers.range, size) : { kind: 'none' };
  if (range.kind === 'unsatisfiable') {
    return reply(416, { ...base, 'Content-Range': `bytes */${size}`, 'Content-Length': 0 });
  }
  const partial = range.kind === 'range';
  const start = partial ? range.start : 0;
  const end = partial ? range.end + 1 : size;
  const bodyLength = end - start;

  const wrongLength = faulty ? intParam(params, 'wrongLength', 0) : 0;
  const dropAfter = faulty && params.has('dropAfter') ? intParam(params, 'dropAfter', 0) : null;
  // `chunked=1`: no Content-Length, the body is sent chunked (a cut connection then ends mid-chunk).
  const chunked = params.get('chunked') === '1';
  const headers = { ...base };
  if (!chunked) headers['Content-Length'] = Math.max(0, bodyLength + wrongLength);
  if (partial) headers['Content-Range'] = `bytes ${start}-${end - 1}/${size}`;
  if (dropAfter !== null || wrongLength !== 0) headers.Connection = 'close';

  entry.status = partial ? 206 : 200;
  res.writeHead(entry.status, headers);
  if (req.method === 'HEAD') {
    res.end();
    return;
  }

  const throttle = intParam(params, 'throttle', 0);
  const limit = dropAfter === null ? bodyLength : Math.min(bodyLength, dropAfter);
  await writeBody(res, start, start + limit, seed, throttle);
  // A dropped connection and a body shorter than its Content-Length both end by closing the socket.
  if ((dropAfter !== null && dropAfter < bodyLength) || wrongLength > 0) {
    res.socket?.destroy();
    return;
  }
  res.end();
}

// Writes bytes [start, end) of the virtual file at `bytesPerSecond` (0 = unthrottled). Each chunk is awaited
// until it has been handed to the socket, which is both the back pressure and what makes a following
// destroy lose nothing.
async function writeBody(res, start, end, seed, bytesPerSecond) {
  const step = bytesPerSecond > 0 ? Math.max(1, Math.floor((bytesPerSecond * THROTTLE_TICK_MS) / 1000)) : CHUNK;
  for (let at = start; at < end && !res.destroyed; at += step) {
    await new Promise((resolve) => res.write(slice(at, Math.min(end, at + step), seed), () => resolve()));
    if (bytesPerSecond > 0 && at + step < end) await sleep(THROTTLE_TICK_MS);
  }
}
