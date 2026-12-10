import { spawn, spawnSync } from 'node:child_process';
import { createDecipheriv, createHash, randomBytes } from 'node:crypto';
import { existsSync, readFileSync } from 'node:fs';
import http from 'node:http';
import https from 'node:https';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import assert from 'node:assert/strict';
import { After, AfterAll } from '@cucumber/cucumber';

// Support for the @mock-store step definitions (task REF-401). They drive the mock store
// service of tools/mock-store (built by REF-402 to REF-413) over real HTTP. Until that service
// exists every step that needs it fails with "mock store not reachable" (connection refused),
// which is why every @mock-store scenario is deferred (@wip @REF-4xx). Deferred scenarios never
// reach these steps (tools/bdd/tooling-skip.js); REF-417 removes the @wip tags.
//
// The wire shapes below (paths, field names, seed accounts) are PROVISIONAL: the spec fixes the
// behaviour and error codes, not the JSON. The task that builds each part of the service
// (named in the feature files) may adjust them here, in this one file, when it makes the
// scenarios pass. Everything that is a guess is collected in WIRE and SEED.
//
// Plain node:http/node:https is used instead of fetch because fetch cannot trust the repository's
// development CA or map mock-store.golpo.test to a configured address (that needs undici's
// Agent, which is not a dependency), and the sign-in flow needs the raw redirect.

const root = resolve(dirname(fileURLToPath(import.meta.url)), '../../..');
export const repoRoot = root;
export const mockStoreDir = join(root, 'tools/mock-store');

/** Where the service listens and how to reach it. Environment overrides for CI and developers. */
export function config() {
  const caPath = process.env.MOCK_STORE_CA ?? join(mockStoreDir, 'pki/ca.pem');
  return {
    // The documented address (design D8/D9): HTTPS on the development name, port 8443.
    url: process.env.MOCK_STORE_URL ?? 'https://mock-store.golpo.test:8443',
    // The development name resolves here (emulator DNS / hosts file in CI); loopback on a laptop.
    address: process.env.MOCK_STORE_ADDRESS ?? '127.0.0.1',
    caPath,
    controlToken: process.env.MOCK_STORE_CONTROL_TOKEN ?? 'golpo-mock-store-control',
    container: process.env.MOCK_STORE_CONTAINER ?? 'golpo-mock-store',
    logFile: process.env.MOCK_STORE_LOG_FILE ?? null,
  };
}

/** Provisional seed data: accounts with their seeded credit balances. All share one password. */
export const SEED = {
  password: process.env.MOCK_STORE_PASSWORD ?? 'golpo-test-password',
  accounts: { reader: { credits: 3 }, empty: { credits: 0 }, other: { credits: 3 } },
  clientId: 'org.golpo.mockstore',
  redirectUris: ['golpo-plugin://callback/org.golpo.mockstore', 'golpo-open-plugin://callback/org.golpo.mockstore'],
};

/** Provisional endpoint paths (the spec names only /about, /v1/..., /plugins/... and the admin interface). */
export const WIRE = {
  health: '/healthz',
  about: '/about',
  titles: '/v1/titles',
  authorize: '/oauth/authorize',
  token: '/oauth/token',
  revoke: '/oauth/revoke',
  account: '/v1/account',
  library: '/v1/library',
  purchases: '/v1/purchases',
  adminFaults: '/admin/faults',
  adminReset: '/admin/reset',
  adminConfig: '/admin/config',
  controlHeader: 'x-control-token',
};

/**
 * SEAM (REF-417): lifecycle of the service for the whole BDD run. REF-402 starts the service
 * in-process on an ephemeral loopback port (plain HTTP: TLS arrives with REF-405) unless
 * MOCK_STORE_URL names a service that is already running (make mock-store-up or
 * make mock-store-node), in which case nothing is started. REF-417 replaces the in-process start
 * by podman and TLS. The start is idempotent because scenarios call requireService() lazily and
 * repeatedly; the service is stopped after the last scenario (AfterAll below).
 */
export const serviceLifecycle = {
  started: false,
  app: null,
  async start() {
    if (this.started) return;
    this.started = true;
    if (process.env.MOCK_STORE_URL) return;
    const { createApp } = await import(pathToFileURL(join(mockStoreDir, 'src/app.ts')).href);
    const app = createApp({ port: 0, host: '127.0.0.1', controlToken: config().controlToken });
    const { url } = await app.listen();
    this.app = app;
    process.env.MOCK_STORE_URL = url;
  },
  async stop() {
    const app = this.app;
    this.app = null;
    this.started = false;
    if (app) {
      delete process.env.MOCK_STORE_URL;
      await app.close(500);
    }
  },
};

/** Low-level request: no redirects followed, development CA trusted unless `trustDevCa` is false. */
export function request(method, target, { headers = {}, body, form, json, trustDevCa = true, timeoutMs = 15000 } = {}) {
  const cfg = config();
  const url = new URL(target, cfg.url);
  const lib = url.protocol === 'https:' ? https : http;
  const h = { ...headers };
  let payload = body;
  if (json !== undefined) {
    payload = JSON.stringify(json);
    h['content-type'] ??= 'application/json';
  } else if (form !== undefined) {
    payload = new URLSearchParams(form).toString();
    h['content-type'] ??= 'application/x-www-form-urlencoded';
  }
  if (payload !== undefined) h['content-length'] = Buffer.byteLength(payload);
  const options = { method, headers: h, timeout: timeoutMs };
  if (trustDevCa && url.protocol === 'https:' && existsSync(cfg.caPath)) options.ca = readFileSync(cfg.caPath);
  // Map every name (mock-store.golpo.test) to the configured address, as the test environment does.
  options.lookup = (_host, opts, cb) =>
    opts && opts.all ? cb(null, [{ address: cfg.address, family: 4 }]) : cb(null, cfg.address, 4);
  return new Promise((resolveResponse, reject) => {
    const req = lib.request(url, options, (res) => {
      const chunks = [];
      res.on('data', (c) => chunks.push(c));
      res.on('end', () => {
        const buf = Buffer.concat(chunks);
        resolveResponse({
          status: res.statusCode,
          headers: res.headers,
          body: buf,
          text: buf.toString('utf8'),
          json() {
            return JSON.parse(buf.toString('utf8'));
          },
        });
      });
    });
    req.on('timeout', () => req.destroy(new Error(`timeout after ${timeoutMs} ms`)));
    req.on('error', reject);
    if (payload !== undefined) req.write(payload);
    req.end();
  });
}

/** Per-scenario state. Created on first use and held on the world, so nothing leaks across scenarios. */
class Session {
  res = null; // last response
  accounts = new Map(); // name -> { token, refresh, credits, purchases: [], bought: [] }
  current = null; // name of the account steps act on by default
  search = null; // { marketplace, res }
  licences = new Map(); // titleId + account -> licence json
  titleId = null; // last owned title
  started = []; // processes or make targets this scenario started
  state = {};
}

export function store(world) {
  world.mockStore ??= new Session();
  return world.mockStore;
}

/** Parse a "METHOD /path" string. */
export function splitCall(call) {
  const m = /^([A-Z]+)\s+(\S+)$/.exec(call);
  assert.ok(m, `expected "METHOD /path", got ${JSON.stringify(call)}`);
  return { method: m[1], path: m[2] };
}

export async function get(world, path, opts = {}) {
  const s = store(world);
  s.res = await request('GET', path, opts);
  return s.res;
}

function bearer(token) {
  return { authorization: `Bearer ${token}` };
}

/** Reaches the service or throws a clear error. Starts it through the lifecycle seam first. */
export async function requireService() {
  await serviceLifecycle.start();
  try {
    const res = await request('GET', WIRE.health, { timeoutMs: 5000 });
    assert.ok(res.status >= 200 && res.status < 300, `GET ${WIRE.health} answered ${res.status}`);
  } catch (e) {
    throw new Error(`mock store not reachable at ${config().url} (${e.code ?? e.message}); start it with make mock-store-up`, { cause: e });
  }
}

/** Polls the health endpoint until it answers 2xx or `seconds` passed. Returns elapsed seconds. */
export async function waitForHealth(seconds, { abort } = {}) {
  const started = Date.now();
  let last = null;
  while ((Date.now() - started) / 1000 < seconds) {
    abort?.();
    try {
      const res = await request('GET', WIRE.health, { timeoutMs: 2000 });
      if (res.status >= 200 && res.status < 300) return (Date.now() - started) / 1000;
      last = `status ${res.status}`;
    } catch (e) {
      last = e.code ?? e.message;
    }
    await new Promise((r) => setTimeout(r, 250));
  }
  throw new Error(`health endpoint ${config().url}${WIRE.health} did not answer within ${seconds} seconds (last: ${last})`);
}

/** True when nothing answers on the health endpoint. */
export async function isDown() {
  try {
    await request('GET', WIRE.health, { timeoutMs: 2000 });
    return false;
  } catch {
    return true;
  }
}

// ---- admin interface ----

export function adminHeaders() {
  return { [WIRE.controlHeader]: config().controlToken };
}

export async function admin(method, path, json) {
  const res = await request(method, path, { headers: adminHeaders(), json });
  assert.ok(res.status < 300, `admin ${method} ${path} answered ${res.status}: ${res.text}`);
  return res;
}

export async function resetService() {
  await admin('POST', WIRE.adminReset);
}

/** Switch a fault on for a seeded account (`account` is its username) or globally (null). */
export async function enableFault(fault, account, extra = {}) {
  await admin('POST', WIRE.adminFaults, { fault, account, ...extra });
}

export async function clearFaults(account) {
  await admin('DELETE', `${WIRE.adminFaults}${account ? `?account=${encodeURIComponent(account)}` : ''}`);
}

// ---- sign-in ----

const b64url = (buf) => buf.toString('base64url');

export function newPkce() {
  const verifier = b64url(randomBytes(32));
  return { verifier, challenge: b64url(createHash('sha256').update(verifier).digest()) };
}

export function authorizeQuery({ redirectUri = SEED.redirectUris[0], challenge, state = b64url(randomBytes(8)) }) {
  return new URLSearchParams({
    response_type: 'code',
    client_id: SEED.clientId,
    redirect_uri: redirectUri,
    code_challenge: challenge,
    code_challenge_method: 'S256',
    state,
  }).toString();
}

/** Opens the page, posts the credentials and approval; returns the response of the submit. */
export async function submitSignIn({ username, password = SEED.password, redirectUri = SEED.redirectUris[0], challenge }) {
  const query = authorizeQuery({ redirectUri, challenge });
  const page = await request('GET', `${WIRE.authorize}?${query}`);
  assert.equal(page.status, 200, `authorization page answered ${page.status}: ${page.text.slice(0, 200)}`);
  return request('POST', `${WIRE.authorize}?${query}`, { form: { username, password, approve: '1' } });
}

export function codeFrom(res) {
  assert.ok([302, 303].includes(res.status), `expected a redirect, got ${res.status}: ${res.text.slice(0, 200)}`);
  const location = new URL(res.headers.location);
  const code = location.searchParams.get('code');
  assert.ok(code, `redirect ${res.headers.location} carries no code`);
  return { code, location };
}

export function exchangeCode({ code, verifier, redirectUri = SEED.redirectUris[0] }) {
  return request('POST', WIRE.token, {
    form: { grant_type: 'authorization_code', code, code_verifier: verifier, redirect_uri: redirectUri, client_id: SEED.clientId },
  });
}

export function refreshGrant(refreshToken) {
  return request('POST', WIRE.token, { form: { grant_type: 'refresh_token', refresh_token: refreshToken, client_id: SEED.clientId } });
}

/** Full browser sign-in for a seeded account; registers it in the session and makes it current. */
export async function signIn(world, username) {
  const s = store(world);
  const { verifier, challenge } = newPkce();
  const { code } = codeFrom(await submitSignIn({ username, challenge }));
  const res = await exchangeCode({ code, verifier });
  assert.equal(res.status, 200, `token exchange answered ${res.status}: ${res.text}`);
  const t = res.json();
  const entry = { username, token: t.access_token, refresh: t.refresh_token, bought: [] };
  s.accounts.set(username, entry);
  s.current = username;
  return entry;
}

export function account(world, name) {
  const s = store(world);
  const a = s.accounts.get(name ?? s.current);
  assert.ok(a, `no signed-in account ${JSON.stringify(name ?? s.current)} in this scenario`);
  return a;
}

export async function callAs(world, name, method, path, opts = {}) {
  const a = account(world, name);
  const res = await request(method, path, { ...opts, headers: { ...bearer(a.token), ...(opts.headers ?? {}) } });
  store(world).res = res;
  return res;
}

// ---- catalogue, purchases ----

/** Titles from the catalogue that can be bought with a credit, in catalogue order. */
export async function creditEligibleTitles(marketplace = 'us') {
  const res = await request('GET', `${WIRE.titles}?marketplace=${marketplace}`);
  assert.equal(res.status, 200, `catalogue listing answered ${res.status}: ${res.text.slice(0, 200)}`);
  const items = res.json().items;
  const eligible = items.filter((t) => t.creditEligible === true);
  assert.ok(eligible.length > 0, 'the seeded catalogue has no credit-eligible title in marketplace ' + marketplace);
  return eligible;
}

export async function balanceOf(world, name) {
  const res = await callAs(world, name, 'GET', WIRE.account);
  assert.equal(res.status, 200, `account answered ${res.status}: ${res.text}`);
  return res.json();
}

export function buy(world, name, titleId, { method = 'credit', key = randomBytes(8).toString('hex') } = {}) {
  return callAs(world, name, 'POST', WIRE.purchases, { json: { titleId, method }, headers: { 'idempotency-key': key } });
}

/** Buys `n` distinct credit-eligible titles for the account; returns the purchases. */
export async function buyTitles(world, name, n, skipTitleIds = []) {
  const a = account(world, name);
  const titles = (await creditEligibleTitles()).filter((t) => !skipTitleIds.includes(t.id));
  assert.ok(titles.length >= n, `need ${n} credit-eligible titles, the catalogue has ${titles.length}`);
  for (const t of titles.slice(0, n)) {
    const res = await buy(world, a.username, t.id);
    assert.ok([200, 201].includes(res.status), `purchase of ${t.id} answered ${res.status}: ${res.text}`);
    const purchase = res.json();
    a.bought.push({ titleId: t.id, purchase });
    store(world).titleId = t.id;
  }
  return a.bought.slice(-n);
}

// ---- licence, files, decryption ----

export async function fetchLicence(world, name, titleId) {
  const res = await callAs(world, name, 'GET', `${WIRE.titles}/${encodeURIComponent(titleId)}/licence`);
  assert.equal(res.status, 200, `licence answered ${res.status}: ${res.text}`);
  const licence = res.json();
  store(world).licences.set(`${name ?? store(world).current}:${titleId}`, licence);
  return licence;
}

export function decrypt(ciphertext, keyB64, ivB64) {
  const key = Buffer.from(keyB64, 'base64');
  assert.equal(key.length, 32, 'the content key must be 32 bytes (AES-256)');
  const d = createDecipheriv('aes-256-ctr', key, Buffer.from(ivB64, 'base64'));
  return Buffer.concat([d.update(ciphertext), d.final()]);
}

export const sha256 = (buf) => createHash('sha256').update(buf).digest('hex');

/** Downloads a licence file over its signed URL (no bearer token: the signature is the credential). */
export function downloadFile(file, opts = {}) {
  return request('GET', file.url, opts);
}

/** The plain audio digests the catalogue publishes per chapter (details endpoint). */
export async function catalogueChapters(titleId) {
  const res = await request('GET', `${WIRE.titles}/${encodeURIComponent(titleId)}`);
  assert.equal(res.status, 200, `title details answered ${res.status}`);
  return res.json().chapters;
}

// ---- audio ----

/** Duration in seconds of an MP3 (MPEG 1/2 Layer III, walking frame headers). */
export function mp3Seconds(buf) {
  const rates = { 3: [44100, 48000, 32000], 2: [22050, 24000, 16000], 0: [11025, 12000, 8000] };
  const br1 = [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320];
  const br2 = [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160];
  let pos = 0;
  if (buf.slice(0, 3).toString() === 'ID3') pos = 10 + ((buf[6] << 21) | (buf[7] << 14) | (buf[8] << 7) | buf[9]);
  let seconds = 0;
  let frames = 0;
  while (pos + 4 <= buf.length) {
    if (buf[pos] !== 0xff || (buf[pos + 1] & 0xe0) !== 0xe0) {
      pos += 1;
      continue;
    }
    const version = (buf[pos + 1] >> 3) & 3;
    const layer = (buf[pos + 1] >> 1) & 3;
    const bi = buf[pos + 2] >> 4;
    const si = (buf[pos + 2] >> 2) & 3;
    if (version === 1 || layer !== 1 || bi === 0 || bi === 15 || si === 3) {
      pos += 1;
      continue;
    }
    const rate = rates[version][si];
    const kbps = (version === 3 ? br1 : br2)[bi];
    const samples = version === 3 ? 1152 : 576;
    const pad = (buf[pos + 2] >> 1) & 1;
    const len = Math.floor(((version === 3 ? 144 : 72) * kbps * 1000) / rate) + pad;
    seconds += samples / rate;
    frames += 1;
    pos += len;
  }
  assert.ok(frames > 0, 'no MP3 frames found: not an unencrypted MP3 clip');
  return seconds;
}

// ---- process helpers (start/stop scenarios) ----

/** Runs a command at the repository root and returns {code, stdout, stderr}. */
export function runAtRoot(command, args = [], { env = {}, timeoutMs = 300000 } = {}) {
  const r = spawnSync(command, args, { cwd: root, encoding: 'utf8', env: { ...process.env, ...env }, timeout: timeoutMs });
  return { code: r.status ?? -1, stdout: r.stdout ?? '', stderr: r.stderr ?? '', error: r.error };
}

/** Starts a long-running command (plain Node service) in its own process group; stopped after the scenario. */
export function startDetached(world, command, args) {
  const child = spawn(command, args, { cwd: root, detached: true, stdio: ['ignore', 'pipe', 'pipe'] });
  const out = { stdout: '', stderr: '' };
  child.stdout.on('data', (d) => (out.stdout += d));
  child.stderr.on('data', (d) => (out.stderr += d));
  const exited = new Promise((r) => child.on('close', (code) => r(code)));
  child.on('error', (e) => (out.stderr += String(e)));
  store(world).started.push({ child });
  return { child, out, exited };
}

/** Service logs: a file when MOCK_STORE_LOG_FILE is set, otherwise `podman logs <container>`. */
export function readServiceLogs() {
  const cfg = config();
  if (cfg.logFile) return readFileSync(cfg.logFile, 'utf8');
  const r = spawnSync('podman', ['logs', cfg.container], { encoding: 'utf8' });
  if (r.status !== 0) throw new Error(`cannot read the service logs (podman logs ${cfg.container}: ${r.error?.message ?? r.stderr}); set MOCK_STORE_LOG_FILE`);
  return r.stdout + r.stderr;
}

// Cleanup: only for scenarios that really used the service. Never throws, never runs for deferred
// scenarios (they leave no session behind).
After(async function () {
  const s = this.mockStore;
  if (!s) return;
  for (const { child } of s.started) {
    try {
      process.kill(-child.pid, 'SIGTERM');
    } catch {
      /* already gone */
    }
  }
  if (s.stoppedBy) runAtRoot('make', [s.stoppedBy]);
  if (s.touchedService) {
    try {
      await resetService();
    } catch {
      /* service not reachable: nothing to clean */
    }
  }
});

AfterAll(async function () {
  await serviceLifecycle.stop();
});
