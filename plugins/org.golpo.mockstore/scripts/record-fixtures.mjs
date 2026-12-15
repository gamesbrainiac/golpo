#!/usr/bin/env node
// Records the fixtures of the reference plugin org.golpo.mockstore (task REF-503) from the mock store
// SERVICE (tools/mock-store/), run in-process on 127.0.0.1 over HTTPS with a generated development
// certificate. Nothing else is contacted. Usage:
//
//   node scripts/record-fixtures.mjs            # writes plugins/org.golpo.mockstore/fixtures/*.json
//   node scripts/record-fixtures.mjs --out DIR  # writes elsewhere (the SDK test uses a temp directory)
//
// Reproducible: the service runs with a fixed content secret, a fixed control token, a clock that starts at
// the contract's clock start (2026-01-01T00:00:00Z) and moves only where a case says so, and a seeded random
// source (node:crypto's randomBytes and randomUUID are replaced for this process, so tokens, codes and
// purchase ids come out the same on every run). Two runs write byte-identical files.
//
// Redaction (see fixtures/README.md): every access token, refresh token and authorization code the service
// issued is replaced by the contract's placeholder for its session (access-<s>, refresh-<s>, code-<s>, and
// the -2 forms after one refresh), the licence content key by a fixed fake (32 bytes of 0x11), every URL
// signature by a fixed fake, and the host by https://mock-store.golpo.test. The code_verifier of the
// exchange is [REDACTED] (the plugin draws its own). Cookies, Set-Cookie and server banners are not kept:
// responses keep an allowlist of headers. The seed password is typed into the sign-in page only; no
// request that carries it is saved.
//
// This script keeps its own small HTTP helper instead of importing tools/test/support/mock-store.js:
// that module registers Cucumber hooks at import and cannot be loaded outside a cucumber run.

import crypto, { createHash } from 'node:crypto';
import { syncBuiltinESMExports } from 'node:module';
import { spawnSync } from 'node:child_process';
import { mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import http from 'node:http';
import https from 'node:https';

const SCRIPT_DIR = dirname(fileURLToPath(import.meta.url));
const PLUGIN_DIR = resolve(SCRIPT_DIR, '..');
const MOCK_STORE_DIR = resolve(SCRIPT_DIR, '../../../tools/mock-store');
const DEFAULT_OUT = join(PLUGIN_DIR, 'fixtures');

const HOST = 'mock-store.golpo.test';
const CLIENT_ID = 'org.golpo.mockstore';
const REDIRECT_URI = 'golpo-plugin://callback/org.golpo.mockstore';
const CONTROL_TOKEN = 'golpo-fixture-control-token';
const CONTENT_SECRET = '5c'.repeat(32);
const PASSWORD = 'golpo-test-password';
const T0 = Date.parse('2026-01-01T00:00:00Z');
const FAKE_KEY = Buffer.alloc(32, 0x11).toString('base64');
const FAKE_SIG = 'FAKE'.repeat(11).slice(0, 43);
const ALLOWED_RESPONSE_HEADERS = new Set([
  'cache-control',
  'content-type',
  'idempotent-replayed',
  'pragma',
  'referrer-policy',
  'retry-after',
  'www-authenticate',
  'x-content-type-options',
  'x-golpo-notice',
  'x-golpo-scheme',
]);

// ---- seeded randomness: the service draws tokens, codes and purchase ids from node:crypto ----------------

const SEED = 'golpo mock store fixtures v1';
let counter = 0;
function seededBytes(size) {
  const out = Buffer.alloc(size);
  for (let offset = 0; offset < size; ) {
    const block = createHash('sha256').update(`${SEED}:${counter++}`).digest();
    const n = Math.min(block.length, size - offset);
    block.copy(out, offset, 0, n);
    offset += n;
  }
  return out;
}
crypto.randomBytes = function randomBytes(size, callback) {
  const buffer = seededBytes(size);
  if (typeof callback === 'function') {
    process.nextTick(callback, null, buffer);
    return undefined;
  }
  return buffer;
};
crypto.randomUUID = function randomUUID() {
  const b = seededBytes(16);
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  const h = b.toString('hex');
  return `${h.slice(0, 8)}-${h.slice(8, 12)}-${h.slice(12, 16)}-${h.slice(16, 20)}-${h.slice(20)}`;
};
syncBuiltinESMExports();

// ---- the service -------------------------------------------------------------------------------------------

for (const key of Object.keys(process.env)) if (key.startsWith('MOCK_STORE_')) delete process.env[key];

let now = T0;
const clock = () => now;
let service = null;

async function startService() {
  const pki = mkdtempSync(join(tmpdir(), 'golpo-mock-store-fixtures-'));
  const gen = spawnSync('sh', [join(MOCK_STORE_DIR, 'pki/gen.sh'), '--out', pki], { encoding: 'utf8' });
  if (gen.status !== 0) throw new Error(`pki/gen.sh failed: ${gen.stderr}`);
  const { createApp } = await import(pathToFileURL(join(MOCK_STORE_DIR, 'src/app.ts')).href);
  const { parseContentSecret } = await import(pathToFileURL(join(MOCK_STORE_DIR, 'src/content/index.ts')).href);
  const app = createApp({
    port: 0,
    host: '127.0.0.1',
    controlToken: CONTROL_TOKEN,
    contentSecret: parseContentSecret(CONTENT_SECRET),
    clock,
    tlsCertFile: join(pki, 'server.pem'),
    tlsKeyFile: join(pki, 'server.key'),
  });
  const { port } = await app.listen();
  service = { app, port, pki, origin: `https://${HOST}:${port}`, ca: readFileSync(join(pki, 'ca.pem')) };
}

async function stopService() {
  if (!service) return;
  await service.app.close(500);
  rmSync(service.pki, { recursive: true, force: true });
  service = null;
}

/** One HTTPS request to the local service; every name maps to 127.0.0.1 as in the test environment. */
function request(method, path, { headers = {}, form, json } = {}) {
  const h = { ...headers };
  let payload;
  if (json !== undefined) {
    payload = JSON.stringify(json);
    h['content-type'] = 'application/json';
  } else if (form !== undefined) {
    payload = new URLSearchParams(form).toString();
    h['content-type'] = 'application/x-www-form-urlencoded';
  }
  if (payload !== undefined) h['content-length'] = Buffer.byteLength(payload);
  const url = new URL(path, service.origin);
  return new Promise((resolveResponse, reject) => {
    const req = https.request(
      url,
      {
        method,
        headers: h,
        ca: service.ca,
        timeout: 15000,
        lookup: (_host, opts, cb) => (opts && opts.all ? cb(null, [{ address: '127.0.0.1', family: 4 }]) : cb(null, '127.0.0.1', 4)),
      },
      (res) => {
        const chunks = [];
        res.on('data', (c) => chunks.push(c));
        res.on('end', () => {
          const body = Buffer.concat(chunks);
          resolveResponse({ status: res.statusCode, headers: res.headers, text: body.toString('utf8') });
        });
      },
    );
    req.on('timeout', () => req.destroy(new Error(`timeout: ${method} ${path}`)));
    req.on('error', reject);
    if (payload !== undefined) req.write(payload);
    req.end();
  });
}

const admin = async (method, path, json) => {
  const res = await request(method, path, { headers: { 'x-control-token': CONTROL_TOKEN }, json });
  if (res.status >= 300) throw new Error(`admin ${method} ${path} answered ${res.status}: ${res.text}`);
  return res;
};

async function reset() {
  await admin('POST', '/admin/reset');
  now = T0;
}

// ---- redaction ----------------------------------------------------------------------------------------------

/** real value -> placeholder; applied to the whole file text when it is written. */
const aliases = new Map();
const alias = (real, placeholder) => {
  if (typeof real !== 'string' || real === '') throw new Error(`no value to redact for ${placeholder}`);
  aliases.set(real, placeholder);
};

/** A session: the signed-in user of one scenario, with the tokens the service issued to it. */
const sessions = new Map();
function newSession(name) {
  const s = { name, issued: 0, access: undefined, refresh: undefined };
  sessions.set(name, s);
  return s;
}
/** Registers the tokens of an answer: the first pair is the base placeholder, later pairs get -<n>. */
function issue(s, body) {
  s.issued += 1;
  const suffix = s.issued === 1 ? '' : `-${s.issued}`;
  alias(body.access_token, `access-${s.name}${suffix}`);
  alias(body.refresh_token, `refresh-${s.name}${suffix}`);
  s.access = body.access_token;
  s.refresh = body.refresh_token;
}

// ---- fixtures -----------------------------------------------------------------------------------------------

/** Fixture files: area -> fixtures in recording order. */
const files = new Map();
const seenKeys = new Set();
function record(area, fixture) {
  const key = JSON.stringify(fixture);
  if (seenKeys.has(key)) return; // the same request answered the same way by an earlier case
  seenKeys.add(key);
  if (!files.has(area)) files.set(area, []);
  files.get(area).push(fixture);
}

const pinned = (headers) => {
  const out = {};
  if (headers.authorization !== undefined) out.authorization = headers.authorization;
  if (headers['idempotency-key'] !== undefined) out['idempotency-key'] = headers['idempotency-key'];
  return out;
};

function requestPart({ method, path, headers = {}, form, json }) {
  const part = { method, url: `https://${HOST}${path}` };
  const kept = pinned(headers);
  if (Object.keys(kept).length > 0) part.headers = Object.fromEntries(Object.entries(kept).sort(([a], [b]) => (a < b ? -1 : 1)));
  if (form !== undefined) part.body = { form: Object.entries(form) };
  if (json !== undefined) part.body = { json };
  return part;
}

function responsePart(res) {
  const headers = {};
  for (const [name, value] of Object.entries(res.headers)) {
    if (ALLOWED_RESPONSE_HEADERS.has(name.toLowerCase())) headers[name.toLowerCase()] = value;
  }
  const out = { status: res.status };
  if (Object.keys(headers).length > 0) out.headers = Object.fromEntries(Object.entries(headers).sort(([a], [b]) => (a < b ? -1 : 1)));
  if (res.text !== '') {
    let json;
    try {
      json = JSON.parse(res.text);
    } catch {
      json = undefined;
    }
    out.body = json === undefined ? res.text : { json };
  }
  return out;
}

/** Calls the service, checks the status and records the exchange in `area` (null: not recorded). */
async function call(area, s, method, path, { json, form, key, token = true, extra = {}, expect } = {}) {
  const headers = { ...extra };
  if (s && token) headers.authorization = `Bearer ${s.access}`;
  if (key !== undefined) headers['idempotency-key'] = key;
  const res = await request(method, path, { headers, json, form });
  if (expect !== undefined && res.status !== expect) {
    throw new Error(`${method} ${path} answered ${res.status}, expected ${expect}: ${res.text}`);
  }
  if (res.status === 200 && path.includes('/licence')) alias(JSON.parse(res.text).key, FAKE_KEY);
  if (area) record(area, { request: requestPart({ method, path, headers, json, form }), response: responsePart(res) });
  return res;
}

/** A hand-written answer (synthetic): the service cannot produce it. `pin` names the placeholder values. */
function synthetic(area, { method, path, pin = {}, json, form, status, headers = {}, body }) {
  const request = { method, url: `https://${HOST}${path}` };
  if (Object.keys(pin).length > 0) request.headers = pin;
  if (form !== undefined) request.body = { form: Object.entries(form) };
  if (json !== undefined) request.body = { json };
  const response = { status };
  if (Object.keys(headers).length > 0) response.headers = headers;
  if (body !== undefined) response.body = { json: body };
  record(area, { request, response });
}

/** A simulated network failure (synthetic): the service never answers. */
function failure(area, { method, path, pin = {}, form, reason }) {
  const request = { method, url: `https://${HOST}${path}` };
  if (Object.keys(pin).length > 0) request.headers = pin;
  if (form !== undefined) request.body = { form: Object.entries(form) };
  record(area, { request, failure: { reason } });
}

// ---- the sign-in and the token endpoint -----------------------------------------------------------------

const b64url = (buf) => buf.toString('base64url');
const pkce = () => {
  const verifier = b64url(seededBytes(32));
  return { verifier, challenge: b64url(createHash('sha256').update(verifier).digest()) };
};

/** The sign-in page flow of the host's sheet: authorize, submit the credentials, read the code. */
async function signIn(name, username) {
  const s = newSession(name);
  const { verifier, challenge } = pkce();
  const query = new URLSearchParams({
    response_type: 'code',
    client_id: CLIENT_ID,
    redirect_uri: REDIRECT_URI,
    code_challenge: challenge,
    code_challenge_method: 'S256',
    state: b64url(seededBytes(8)),
  }).toString();
  const page = await request('GET', `/oauth/authorize?${query}`);
  if (page.status !== 200) throw new Error(`sign-in page answered ${page.status}`);
  const formToken = /name="form_token" value="([^"]*)"/.exec(page.text)?.[1] ?? '';
  const submit = await request('POST', `/oauth/authorize?${query}`, {
    form: { username, password: PASSWORD, form_token: formToken, approve: '1' },
  });
  if (submit.status !== 302 && submit.status !== 303) throw new Error(`sign-in answered ${submit.status}`);
  const code = new URL(submit.headers.location).searchParams.get('code');
  alias(code, `code-${name}`);
  const form = { grant_type: 'authorization_code', code, code_verifier: verifier, redirect_uri: REDIRECT_URI, client_id: CLIENT_ID };
  const res = await request('POST', '/oauth/token', { form });
  if (res.status !== 200) throw new Error(`code exchange of ${name} answered ${res.status}`);
  record('sign-in', {
    request: requestPart({ method: 'POST', path: '/oauth/token', form: { ...form, code_verifier: '[REDACTED]' } }),
    response: responsePart(res),
  });
  issue(s, JSON.parse(res.text));
  return s;
}

/** The refresh grant with the session's current refresh token (the one the plugin holds). */
async function refresh(area, s, expect = 200) {
  const form = { grant_type: 'refresh_token', refresh_token: s.refresh, client_id: CLIENT_ID };
  const res = await call(area, null, 'POST', '/oauth/token', { form, expect });
  if (res.status === 200) issue(s, JSON.parse(res.text));
  return res;
}

// ---- the store's data (not recorded unless a case says so) --------------------------------------------

/** Buys a title with the session's account, without recording the request (set-up). */
async function setupPurchase(s, titleId, key) {
  const res = await call(null, s, 'POST', '/v1/purchases', { json: { titleId, method: 'credit' }, key, expect: 201 });
  return JSON.parse(res.text);
}

const SETUP_KEY = (name) => `setup-${name}-0001`;
const CONFIRM = (n) => `T${n}`.padEnd(22, 'A');

// ---- the cases ----------------------------------------------------------------------------------------------

async function cases() {
  // Sign-in and the token exchange.
  await reset();
  let s = await signIn('signin', 'reader');
  await call('account', s, 'GET', '/v1/account', { expect: 200 }); // the account read that ends the sign-in scenario

  await reset(); // the user cancels: no request is made

  await reset();
  await signIn('unverified', 'reader');

  await reset();
  const bogus = 'not-issued-code-for-fixtures-0001';
  alias(bogus, 'code-exchange-rejected');
  const bogusForm = { grant_type: 'authorization_code', code: bogus, code_verifier: '[REDACTED]', redirect_uri: REDIRECT_URI, client_id: CLIENT_ID };
  const rejectedRes = await request('POST', '/oauth/token', {
    form: { ...bogusForm, code_verifier: pkce().verifier },
  });
  if (rejectedRes.status !== 400) throw new Error(`a bogus code answered ${rejectedRes.status}`);
  record('sign-in', { request: requestPart({ method: 'POST', path: '/oauth/token', form: bogusForm }), response: responsePart(rejectedRes) });

  // Refresh after a 401: the access token is refused once (expired-token fault), the refresh succeeds, the retry works.
  await reset();
  s = await signIn('refresh-ok', 'reader');
  await admin('POST', '/admin/faults', { fault: 'expired-token', account: 'reader', times: 1 });
  await call('refresh', s, 'GET', '/v1/account', { expect: 401 });
  await refresh('refresh', s);
  await call('account', s, 'GET', '/v1/account', { expect: 200 });

  // Refresh token revoked: the family ends (set-up revoke, not recorded); the access token and the refresh fail.
  await reset();
  s = await signIn('refresh-revoked', 'reader');
  await request('POST', '/oauth/revoke', { form: { token: s.refresh, client_id: CLIENT_ID } });
  await call('refresh', s, 'GET', '/v1/account', { expect: 401 });
  await refresh('refresh', s, 400);

  // Concurrent calls: three requests find the token refused at once (two faults), one refresh serves them all.
  await reset();
  s = await signIn('refresh-burst', 'reader');
  await admin('POST', '/admin/faults', { fault: 'expired-token', account: 'reader', times: 2 });
  await call('details', null, 'GET', '/v1/titles/moby-dick?marketplace=us', { token: false, expect: 200 });
  await call('refresh', s, 'GET', '/v1/account', { expect: 401 });
  await call('refresh', s, 'GET', '/v1/library', { expect: 401 });
  await refresh('refresh', s);
  await call('account', s, 'GET', '/v1/account', { expect: 200 });
  await call('library', s, 'GET', '/v1/library', { expect: 200 });

  // Account summary: the service has no way to hold 3 credits with 2 owned titles, so the account answer is synthetic.
  await reset();
  s = await signIn('summary', 'other');
  synthetic('account', {
    method: 'GET',
    path: '/v1/account',
    pin: { authorization: 'Bearer access-summary' },
    status: 200,
    headers: { 'cache-control': 'no-store, private', 'content-type': 'application/json; charset=utf-8' },
    body: { displayName: 'Other Seed', credits: 3, ownedCount: 2 },
  });

  // Signed-in search: one title owned (set-up purchase), the library lists it.
  await reset();
  s = await signIn('mixed', 'reader');
  await setupPurchase(s, 'dracula', SETUP_KEY('mixed'));
  await call('library', s, 'GET', '/v1/library', { expect: 200 });
  await call('search', null, 'GET', '/v1/titles?marketplace=us', { token: false, expect: 200 });

  // Search without a sign-in: the catalogue, with results, with no results, and the UK marketplace.
  await reset();
  await call('search', null, 'GET', '/v1/titles?marketplace=us', { token: false, expect: 200 });
  await call('search', null, 'GET', '/v1/titles?marketplace=us&q=dracula', { token: false, expect: 200 });
  await call('search', null, 'GET', '/v1/titles?marketplace=us&q=zzz-no-such-title', { token: false, expect: 200 });
  await call('search', null, 'GET', '/v1/titles?marketplace=uk', { token: false, expect: 200 });

  // Title details: available, and unavailable in the UK marketplace.
  await reset();
  await call('details', null, 'GET', '/v1/titles/dracula?marketplace=us', { token: false, expect: 200 });
  await call('details', null, 'GET', '/v1/titles/moby-dick?marketplace=us', { token: false, expect: 200 });
  await call('details', null, 'GET', '/v1/titles/moby-dick?marketplace=uk', { token: false, expect: 404 });

  // Credit offered: credit-eligible, the account has credits, not owned.
  await reset();
  s = await signIn('credit-offered', 'reader');
  await call('details', null, 'GET', '/v1/titles/moby-dick?marketplace=us', { token: false, expect: 200 });
  await call('account', s, 'GET', '/v1/account', { expect: 200 });
  await call('library', s, 'GET', '/v1/library', { expect: 200 });

  // No credits left: the empty account (0 credits).
  await reset();
  s = await signIn('no-credits', 'empty');
  await call('details', null, 'GET', '/v1/titles/moby-dick?marketplace=us', { token: false, expect: 200 });
  await call('account', s, 'GET', '/v1/account', { expect: 200 });
  await call('library', s, 'GET', '/v1/library', { expect: 200 });

  // Already owned: a set-up purchase, then a second purchase is refused (409), details and library show it owned.
  await reset();
  s = await signIn('already-owned', 'reader');
  await setupPurchase(s, 'dracula', SETUP_KEY('already-owned'));
  await call('purchase', s, 'POST', '/v1/purchases', { json: { titleId: 'dracula', method: 'credit' }, key: CONFIRM(8), expect: 409 });
  await call('library', s, 'GET', '/v1/library/dracula', { expect: 200 }); // acquire's ownership check (REF-509)
  await call('details', null, 'GET', '/v1/titles/dracula?marketplace=us', { token: false, expect: 200 });
  await call('account', s, 'GET', '/v1/account', { expect: 200 });
  await call('library', s, 'GET', '/v1/library', { expect: 200 });

  // Purchases: acquire's ownership check first (REF-509: not owned, an unknown id), success, the check again (now
  // owned), idempotent replay with the same key, not credit-eligible.
  await reset();
  s = await signIn('buy', 'reader');
  const buyBody = { titleId: 'moby-dick', method: 'credit' };
  await call('library', s, 'GET', '/v1/library/moby-dick', { expect: 403 });
  await call('library', s, 'GET', '/v1/library/a-christmas-carol', { expect: 403 });
  await call('library', s, 'GET', '/v1/library/no-such-title', { expect: 404 });
  await call('purchase', s, 'POST', '/v1/purchases', { json: buyBody, key: CONFIRM(1), expect: 201 });
  await call('library', s, 'GET', '/v1/library/moby-dick', { expect: 200 });
  await call('purchase', s, 'POST', '/v1/purchases', { json: buyBody, key: CONFIRM(1), expect: 201 });
  await call('purchase', s, 'POST', '/v1/purchases', { json: { titleId: 'a-christmas-carol', method: 'credit' }, key: CONFIRM(7), expect: 422 });

  // Insufficient credits: a fault refuses a purchase that would have succeeded (one triggering).
  await reset();
  s = await signIn('insufficient', 'reader');
  await admin('POST', '/admin/faults', { fault: 'insufficient-credit', account: 'reader', times: 1 });
  await call('library', s, 'GET', '/v1/library/moby-dick', { expect: 403 }); // acquire's ownership check (REF-509)
  await call('purchase', s, 'POST', '/v1/purchases', { json: { titleId: 'moby-dick', method: 'credit' }, key: CONFIRM(2), expect: 402 });

  // Network failure, then the retry: acquire's ownership check finds the title not owned, the purchase request
  // times out (synthetic: the service did answer 201 in reality), then the retry's ownership check finds it owned.
  await reset();
  s = await signIn('retry', 'reader');
  const retryBody = { titleId: 'moby-dick', method: 'credit' };
  await call('library', s, 'GET', '/v1/library/moby-dick', { expect: 403 });
  const realPurchase = await call(null, s, 'POST', '/v1/purchases', { json: retryBody, key: CONFIRM(3), expect: 201 });
  failure('purchase', {
    method: 'POST',
    path: '/v1/purchases',
    pin: { authorization: `Bearer access-retry`, 'idempotency-key': CONFIRM(3) },
    form: undefined,
    reason: 'timeout',
  });
  record('purchase', {
    request: requestPart({ method: 'POST', path: '/v1/purchases', headers: { authorization: `Bearer ${s.access}`, 'idempotency-key': CONFIRM(3) }, json: retryBody }),
    response: responsePart(realPurchase),
  });
  await call('library', s, 'GET', '/v1/library/moby-dick', { expect: 200 });

  // Owned title: the descriptor needs the details and the high licence (the default quality).
  await reset();
  s = await signIn('download', 'reader');
  await setupPurchase(s, 'dracula', SETUP_KEY('download'));
  await call('details', null, 'GET', '/v1/titles/dracula?marketplace=us', { token: false, expect: 200 });
  await call('licence', s, 'GET', '/v1/titles/dracula/licence?quality=high', { expect: 200 });

  // Not owned: the licence is refused with not-entitled.
  await reset();
  s = await signIn('not-owned', 'reader');
  await call('details', null, 'GET', '/v1/titles/moby-dick?marketplace=us', { token: false, expect: 200 });
  await call('licence', s, 'GET', '/v1/titles/moby-dick/licence?quality=high', { expect: 403 });

  // Key absent from logs: the same owned-title descriptor for a second session.
  await reset();
  s = await signIn('key-logs', 'reader');
  await setupPurchase(s, 'dracula', SETUP_KEY('key-logs'));
  await call('details', null, 'GET', '/v1/titles/dracula?marketplace=us', { token: false, expect: 200 });
  await call('licence', s, 'GET', '/v1/titles/dracula/licence?quality=high', { expect: 200 });

  // Fresh URLs on resume: the first licence expires at 00:10:00; the second, a second later, is 00:20:01.
  await reset();
  s = await signIn('resume', 'reader');
  await setupPurchase(s, 'dracula', SETUP_KEY('resume'));
  await call('details', null, 'GET', '/v1/titles/dracula?marketplace=us', { token: false, expect: 200 });
  await call('licence', s, 'GET', '/v1/titles/dracula/licence?quality=high', { expect: 200 });
  now = T0 + 601000;
  await call('licence', s, 'GET', '/v1/titles/dracula/licence?quality=high', { expect: 200 });
  now = T0;

  // Quality: the default high rendition, then the standard one.
  await reset();
  s = await signIn('quality', 'reader');
  await setupPurchase(s, 'dracula', SETUP_KEY('quality'));
  await call('details', null, 'GET', '/v1/titles/dracula?marketplace=us', { token: false, expect: 200 });
  await call('licence', s, 'GET', '/v1/titles/dracula/licence?quality=high', { expect: 200 });
  await call('licence', s, 'GET', '/v1/titles/dracula/licence?quality=standard', { expect: 200 });

  // Defaults: the signed-out search, then the owned descriptor with the default high quality.
  await reset();
  await call('search', null, 'GET', '/v1/titles?marketplace=us', { token: false, expect: 200 });
  s = await signIn('defaults', 'reader');
  await setupPurchase(s, 'dracula', SETUP_KEY('defaults'));
  await call('details', null, 'GET', '/v1/titles/dracula?marketplace=us', { token: false, expect: 200 });
  await call('licence', s, 'GET', '/v1/titles/dracula/licence?quality=high', { expect: 200 });

  // Sign-out: the refresh token is revoked; afterwards it is refused.
  await reset();
  s = await signIn('signout', 'reader');
  await call('signout', null, 'POST', '/oauth/revoke', { form: { token: s.refresh, client_id: CLIENT_ID }, expect: 200 });

  await reset();
  s = await signIn('signout-offline', 'reader');
  failure('signout', {
    method: 'POST',
    path: '/oauth/revoke',
    form: { token: 'refresh-signout-offline', client_id: CLIENT_ID },
    reason: 'offline',
  });

  await reset();
  s = await signIn('signout-revoked', 'reader');
  await call('signout', null, 'POST', '/oauth/revoke', { form: { token: s.refresh, client_id: CLIENT_ID }, expect: 200 });
  await refresh('signout', s, 400);

  // Faults: rate limit (429 with Retry-After), server unavailable (synthetic), slow store (synthetic timeout), offline.
  await reset();
  s = await signIn('rate-limited', 'reader');
  await admin('POST', '/admin/faults', { fault: 'rate-limit', account: 'reader', retryAfterSeconds: 30, times: 1 });
  await call('faults', s, 'GET', '/v1/account', { expect: 429 });

  await reset();
  s = await signIn('unavailable', 'reader');
  synthetic('faults', {
    method: 'GET',
    path: '/v1/account',
    pin: { authorization: 'Bearer access-unavailable' },
    status: 503,
    headers: { 'cache-control': 'no-store, private', 'content-type': 'application/json; charset=utf-8' },
    body: { error: 'service-unavailable', message: 'the store is temporarily unavailable' },
  });

  await reset();
  s = await signIn('slow', 'reader');
  failure('faults', { method: 'GET', path: '/v1/account', pin: { authorization: 'Bearer access-slow' }, reason: 'timeout' });

  await reset();
  s = await signIn('offline', 'reader');
  failure('faults', { method: 'GET', path: '/v1/account', pin: { authorization: 'Bearer access-offline' }, reason: 'offline' });
}

// ---- writing ------------------------------------------------------------------------------------------------

/** Every real value must be gone from a file: the redaction is checked, not assumed. */
function scrub(text) {
  let out = text.split(`https://${HOST}:${service.port}`).join(`https://${HOST}`);
  for (const [real, placeholder] of [...aliases].sort((a, b) => b[0].length - a[0].length)) {
    out = out.split(real).join(placeholder);
  }
  out = out.replace(/sig=[A-Za-z0-9_-]+/g, `sig=${FAKE_SIG}`);
  return out;
}

function writeFiles(dir) {
  mkdirSync(dir, { recursive: true });
  const wanted = new Set([...files.keys()].map((area) => `${area}.json`));
  for (const name of readdirSync(dir)) if (name.endsWith('.json') && !wanted.has(name)) rmSync(join(dir, name));
  for (const area of [...files.keys()].sort()) {
    const text = scrub(`${JSON.stringify({ format: 1, fixtures: files.get(area) }, null, 2)}\n`);
    for (const real of aliases.keys()) {
      if (text.includes(real)) throw new Error(`a real secret is still in ${area}.json`);
    }
    writeFileSync(join(dir, `${area}.json`), text);
  }
}

async function main() {
  const args = process.argv.slice(2);
  const outIndex = args.indexOf('--out');
  const out = outIndex >= 0 ? resolve(args[outIndex + 1]) : DEFAULT_OUT;
  await startService();
  try {
    await cases();
    writeFiles(out);
    process.stdout.write(`recorded ${[...files.values()].reduce((n, list) => n + list.length, 0)} fixtures in ${files.size} files: ${out}\n`);
  } finally {
    await stopService();
  }
}

main().catch((error) => {
  process.stderr.write(`record-fixtures: ${error instanceof Error ? error.stack : error}\n`);
  process.exit(1);
});
