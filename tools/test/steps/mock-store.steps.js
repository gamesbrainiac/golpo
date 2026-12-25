import { Given, When, Then } from '@cucumber/cucumber';
import { existsSync, writeFileSync } from 'node:fs';
import net from 'node:net';
import { join } from 'node:path';
import assert from 'node:assert/strict';
import {
  SEED,
  WIRE,
  account,
  acquireDocumentedPortLock,
  admin,
  authorizeQuery,
  balanceOf,
  buy,
  buyTitles,
  callAs,
  catalogueChapters,
  clearFaults,
  codeFrom,
  config,
  creditEligibleTitles,
  decrypt,
  downloadFile,
  enableFault,
  exchangeCode,
  fetchLicence,
  get,
  isDown,
  mp3Seconds,
  mockStoreDir,
  newPkce,
  readServiceLogs,
  refreshGrant,
  request,
  requireService,
  resetService,
  runAtRoot,
  sha256,
  signIn,
  startDetached,
  useDocumentedAddress,
  store,
  submitSignIn,
  waitForHealth,
  repoRoot,
} from '../support/mock-store.js';
import { runCli, sdk, splitArgs } from '../support/sdk.js';

// Steps of the @mock-store scenarios (task REF-401). Every step really talks to the mock store
// service over HTTP (see ../support/mock-store.js for the base URL, the provisional wire shapes
// and the service-lifecycle seam). Nothing here is a stub: with no service running they fail
// with "mock store not reachable", which is why the scenarios are deferred (@wip @REF-4xx)
// until the service tasks make them pass (REF-417 removes the tags).

/** make start/stop targets build images: allow minutes. Waits for the service or URL expiry: seconds. */
const MAKE_MS = 300000;
const WAIT_MS = 30000;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// ---------------------------------------------------------------- shared setup

Given('the mock store is running with its seed data', async function () {
  await requireService();
  store(this).touchedService = true;
  await resetService();
});

Given('the seeded account {string} with {int} credits is signed in', async function (name, credits) {
  assert.ok(SEED.accounts[name], `unknown seeded account ${name}`);
  assert.equal(SEED.accounts[name].credits, credits, `seed table says ${name} has ${SEED.accounts[name].credits} credits`);
  await signIn(this, name);
  assert.equal((await balanceOf(this, name)).credits, credits, `seeded balance of ${name}`);
});

Given('the seeded account {string} is signed in', async function (name) {
  assert.ok(SEED.accounts[name], `unknown seeded account ${name}`);
  await signIn(this, name);
});

Given('the test enables the {string} fault for account {string}', async function (fault, name) {
  await enableFault(fault, name);
});

Given('the service issues download URLs that expire after {int} second(s)', async function (seconds) {
  await admin('POST', WIRE.adminConfig, { downloadUrlTtlSeconds: seconds });
  store(this).state.urlTtl = seconds;
});

Given('the/an account has bought {int} credit-eligible title(s)', async function (n) {
  await buyTitles(this, null, n);
});

Given('the account {string} has bought {int} credit-eligible title(s)', async function (name, n) {
  const bought = await buyTitles(this, name, n);
  store(this).state.purchaseOf = { name, purchase: bought[0].purchase };
});

Given('the client has requested the licence for the owned title', async function () {
  const s = store(this);
  await fetchLicence(this, null, s.titleId);
});

// ---------------------------------------------------------------- generic assertions

Then('the store answers {int}', function (status) {
  assert.equal(store(this).res.status, status, store(this).res.text.slice(0, 300));
});

Then('the store answers {int} with {string}', function (status, code) {
  const res = store(this).res;
  assert.equal(res.status, status, res.text.slice(0, 300));
  assert.equal(res.json().error, code);
});

Then('the store answers {int} with the error code {string}', function (status, code) {
  const res = store(this).res;
  assert.equal(res.status, status, res.text.slice(0, 300));
  assert.equal(res.json().error, code);
});

// ---------------------------------------------------------------- runs with podman only

Given('no mock store is running', { timeout: MAKE_MS }, async function () {
  // One test run at a time may use the documented port on this machine (other worktrees may be gating).
  await acquireDocumentedPortLock(this);
  // Looks at the documented address, not at the in-process service an earlier scenario may have started.
  const restore = useDocumentedAddress();
  try {
    if (!(await isDown())) {
      // Plain Node first (no podman needed); the container or pod only when something still answers.
      runAtRoot('make', ['mock-store-node-stop']);
      if (!(await isDown())) runAtRoot('make', ['mock-store-down']);
    }
    assert.ok(await isDown(), `a mock store still answers at ${config().url} after stopping it`);
  } finally {
    restore();
  }
});

function startWithMake(world, command) {
  const [cmd, ...args] = splitArgs(command);
  assert.equal(cmd, 'make', `the documented start commands are make targets, got ${command}`);
  const s = store(world);
  s.stoppedBy = 'mock-store-down';
  s.state.start = runAtRoot(cmd, args);
  assert.equal(s.state.start.code, 0, `${command} exited ${s.state.start.code}\n${s.state.start.stdout}${s.state.start.stderr}`);
}

When('a developer runs the documented podman command {string}', { timeout: MAKE_MS }, function (command) {
  startWithMake(this, command);
});

When('the developer runs {string} with the provided YAML through {string}', { timeout: MAKE_MS }, function (_what, command) {
  assert.ok(existsSync(join(mockStoreDir, 'mock-store.kube.yaml')), 'tools/mock-store/mock-store.kube.yaml is missing');
  startWithMake(this, command);
});

When('an end-to-end job runs {string} on CircleCI', function (command) {
  const [cmd, ...args] = splitArgs(command);
  assert.equal(cmd, 'make');
  const s = store(this);
  s.restoreAddress = useDocumentedAddress();
  s.stoppedBy = 'mock-store-node-stop';
  s.state.node = startDetached(this, cmd, args);
});

Then('the health endpoint answers within {int} seconds', { timeout: WAIT_MS }, async function (seconds) {
  await waitForHealth(seconds);
});

Then('the service starts without podman and answers its health endpoint within {int} seconds', { timeout: MAKE_MS }, async function (seconds) {
  const { out, exited } = store(this).state.node;
  // make mock-store-node returns once the service it started in the background is healthy (its own wait is
  // MOCK_STORE_WAIT_SECONDS, 10 by default); a non-zero exit means it never became healthy.
  const code = await exited;
  assert.equal(code, 0, `make mock-store-node exited ${code}:\n${out.stdout}${out.stderr}`);
  await waitForHealth(seconds);
  assert.ok(!/podman/i.test(out.stdout + out.stderr), `the plain Node start used podman:\n${out.stdout}${out.stderr}`);
});

Then('the service listens on the documented port', async function () {
  await new Promise((resolve, reject) => {
    const sock = net.connect({ host: config().address, port: 8443 }, () => {
      sock.end();
      resolve();
    });
    sock.on('error', (e) => reject(new Error(`nothing listens on ${config().address}:8443 (${e.code})`)));
  });
});

Then('the seeded catalogue can be queried', async function () {
  await requireService();
  const listing = await request('GET', `${WIRE.titles}?marketplace=us`);
  assert.equal(listing.status, 200, listing.text.slice(0, 200));
  assert.ok(listing.json().items.length > 0, 'the seeded catalogue is empty');
  const dracula = await request('GET', `${WIRE.titles}?q=dracula&marketplace=us`);
  assert.equal(dracula.status, 200);
  assert.ok(dracula.json().items.length > 0, 'the seeded catalogue has no Dracula');
});

Given('a mock store tree containing a docker command and a {string}', function (fileName) {
  this.createFixtureRepo();
  this.writeFile(`tools/mock-store/${fileName}`, 'FROM node:22\n');
  this.writeFile('tools/mock-store/run.sh', '#!/bin/sh\ndocker run -p 8443:8443 mock-store\n');
  this.writeFile('.circleci/config.yml', 'version: 2.1\njobs:\n  mock-store:\n    steps:\n      - run: make mock-store-node\n');
  this.run('git', ['add', '-A']);
  store(this).state.planted = { fileName, script: 'run.sh' };
});

When('the repository guardrail scans the mock store, its scripts and the CI configuration', function () {
  const script = join(repoRoot, 'tools/guardrails/no-docker.sh');
  assert.ok(existsSync(script), 'tools/guardrails/no-docker.sh does not exist yet');
  this.run('bash', [script]);
});

Then('the guardrail fails and names the docker command and the {string}', function (fileName) {
  this.assertFailed();
  this.assertOutputContains(fileName);
  this.assertOutputContains(store(this).state.planted.script);
});

// ---------------------------------------------------------------- own scheme

When('a client requests {string}', async function (path) {
  await get(this, path);
});

Then('the response names the service as a Golpo test fixture', function () {
  const res = store(this).res;
  assert.equal(res.status, 200, res.text.slice(0, 200));
  assert.match(res.text, /golpo test fixture/i);
});

Then('the response includes the no-third-party-DRM statement', function () {
  assert.match(store(this).res.text, /implements no third[- ]party DRM/i);
});

When('a licence response is returned for the owned title', async function () {
  await fetchLicence(this, null, store(this).titleId);
});

Then('it carries a header identifying the scheme as {string} and the test-only notice', function (scheme) {
  const { headers } = store(this).res;
  assert.equal(headers['x-golpo-scheme'], scheme);
  assert.match(headers['x-golpo-notice'] ?? '', /test/i, 'no test-only notice header (x-golpo-notice)');
});

// ---------------------------------------------------------------- catalogue

When('a client searches the catalogue for {string} in marketplace {string}', async function (q, marketplace) {
  store(this).search = { q, marketplace };
  await get(this, `${WIRE.titles}?q=${encodeURIComponent(q)}&marketplace=${marketplace}`);
});

When('a client searches with marketplace {string}', async function (marketplace) {
  store(this).search = { q: '', marketplace };
  await get(this, `${WIRE.titles}?q=&marketplace=${marketplace}`);
});

const keysOf = (v) => (v && typeof v === 'object' ? Object.entries(v).flatMap(([k, x]) => [k, ...keysOf(x)]) : []);

Then('the matching titles are returned for the US marketplace with a credit-eligible flag and no prices', function () {
  const { res, search } = store(this);
  assert.equal(res.status, 200, res.text.slice(0, 200));
  const items = res.json().items;
  assert.ok(items.length > 0, `no titles matched ${search.q}`);
  for (const t of items) {
    assert.match(`${t.title} ${[].concat(t.authors ?? t.author ?? []).join(' ')}`, new RegExp(search.q, 'i'));
    assert.equal(typeof t.creditEligible, 'boolean', `title ${t.id} has no creditEligible flag`);
    assert.ok((t.marketplaces ?? []).includes(search.marketplace), `title ${t.id} is not listed for ${search.marketplace}`);
  }
  const priced = keysOf(res.json()).filter((k) => /price|cost|amount|currency/i.test(k));
  assert.deepEqual(priced, [], 'the catalogue must not carry prices');
});

When("an unauthenticated client requests a title's sample clip", async function () {
  const list = await request('GET', `${WIRE.titles}?marketplace=us`);
  assert.equal(list.status, 200, list.text.slice(0, 200));
  const first = list.json().items[0];
  assert.ok(first, 'the catalogue is empty');
  store(this).res = await request('GET', `${WIRE.titles}/${encodeURIComponent(first.id)}/sample`);
});

Then('it receives an unencrypted audio clip of at most 60 seconds', function () {
  const res = store(this).res;
  assert.equal(res.status, 200, res.text.slice(0, 200));
  assert.match(res.headers['content-type'] ?? '', /^audio\//);
  const seconds = mp3Seconds(res.body); // fails unless the body is a plain, parseable MP3
  assert.ok(seconds > 0 && seconds <= 60, `sample lasts ${seconds.toFixed(1)} seconds`);
});

// ---------------------------------------------------------------- sign-in

When('a user signs in with valid seeded credentials and approves', async function () {
  const { verifier, challenge } = newPkce();
  store(this).state.signin = { verifier, res: await submitSignIn({ username: 'reader', challenge }) };
});

Then('the browser is redirected to the callback with a code that exchanges for an access and a refresh token', async function () {
  const { verifier, res } = store(this).state.signin;
  const { code, location } = codeFrom(res);
  assert.equal(`${location.protocol}//${location.host}${location.pathname}`, SEED.redirectUris[0]);
  const tokens = await exchangeCode({ code, verifier });
  assert.equal(tokens.status, 200, tokens.text);
  const body = tokens.json();
  assert.ok(body.access_token && body.refresh_token, 'token response lacks an access or a refresh token');
});

const ERROR_TEXT = /error|invalid|not registered|incorrect|wrong|denied/i;

When('an authorization request names the redirect address {string}', async function (redirectUri) {
  const { challenge } = newPkce();
  const query = authorizeQuery({ redirectUri, challenge });
  const page = await request('GET', `${WIRE.authorize}?${query}`);
  const submit = await request('POST', `${WIRE.authorize}?${query}`, {
    form: { username: 'reader', password: SEED.password, approve: '1' },
  });
  store(this).state.attempts = [page, submit];
});

When('the user submits a wrong password', async function () {
  const { challenge } = newPkce();
  store(this).state.attempts = [await submitSignIn({ username: 'reader', password: 'not-the-password', challenge })];
});

Then('the page shows an error and issues no code', function () {
  for (const res of store(this).state.attempts) {
    const location = res.headers.location ?? '';
    assert.ok(!/[?&]code=/.test(location), `a code was issued: ${location}`);
    assert.ok(![301, 302, 303, 307].includes(res.status), `unexpected redirect ${res.status} to ${location}`);
    assert.match(res.text, ERROR_TEXT, 'the page shows no error text');
  }
});

When('a code is exchanged twice or with a wrong PKCE verifier', async function () {
  const wrong = newPkce();
  const first = newPkce();
  const wrongVerifier = await exchangeCode({
    code: codeFrom(await submitSignIn({ username: 'reader', challenge: first.challenge })).code,
    verifier: wrong.verifier,
  });
  const second = newPkce();
  const { code } = codeFrom(await submitSignIn({ username: 'reader', challenge: second.challenge }));
  const once = await exchangeCode({ code, verifier: second.verifier });
  assert.equal(once.status, 200, `the first exchange of a fresh code answered ${once.status}: ${once.text}`);
  const replay = await exchangeCode({ code, verifier: second.verifier });
  store(this).state.grants = [wrongVerifier, replay];
});

Then('the token endpoint answers {string}', function (error) {
  for (const res of store(this).state.grants) {
    assert.equal(res.status, 400, res.text);
    assert.equal(res.json().error, error);
  }
});

When('a screen reader user opens the authorization page', async function () {
  const { challenge } = newPkce();
  await get(this, `${WIRE.authorize}?${authorizeQuery({ challenge })}`);
});

const PX_PER_PT = 4 / 3;
const cssLength = (value, unit) => Number(value) * { px: 1, pt: PX_PER_PT, rem: 16, em: 16 }[unit];

Then('fields have labels, the submit button is at least 44 pt, and text scales to 200% without clipping', function () {
  const { res } = store(this);
  assert.equal(res.status, 200, res.text.slice(0, 200));
  const html = res.text;
  const fields = [...html.matchAll(/<input\b[^>]*>/gi)].map((m) => m[0]).filter((t) => !/type\s*=\s*["']?(hidden|submit|button)/i.test(t));
  assert.ok(fields.length >= 2, `expected username and password fields, found ${fields.length}`);
  for (const f of fields) {
    const id = /\bid\s*=\s*["']([^"']+)/i.exec(f)?.[1];
    const labelled = /aria-label(ledby)?\s*=/i.test(f) || (id && new RegExp(`<label\\b[^>]*\\bfor\\s*=\\s*["']${id}["']`, 'i').test(html));
    assert.ok(labelled, `field without a label: ${f}`);
  }
  const css = [...html.matchAll(/<style\b[^>]*>([\s\S]*?)<\/style>/gi)].map((m) => m[1]).join('\n');
  const heights = [...css.matchAll(/([^{}]+)\{([^}]*)\}/g)]
    .filter(([, selector]) => /button|submit/i.test(selector))
    .flatMap(([, , body]) => [...body.matchAll(/(?:min-)?height\s*:\s*([\d.]+)(px|pt|rem|em)/gi)].map((m) => cssLength(m[1], m[2])));
  assert.ok(heights.some((h) => h >= 44 * PX_PER_PT), `no submit button height of at least 44 pt (found ${JSON.stringify(heights)} px)`);
  assert.ok(!/font-size\s*:\s*[\d.]+px/i.test(css), 'font sizes must be relative so text scales to 200%');
  const viewport = /<meta\b[^>]*name\s*=\s*["']viewport["'][^>]*>/i.exec(html)?.[0] ?? '';
  assert.ok(!/user-scalable\s*=\s*(no|0)|maximum-scale\s*=\s*1(\.0)?\b/i.test(viewport), 'the viewport blocks zooming');
});

// ---------------------------------------------------------------- tokens

When('a client refreshes with a valid refresh token', async function () {
  const a = account(this);
  const res = await refreshGrant(a.refresh);
  store(this).state.refreshed = { old: a.refresh, res };
});

Then('it receives a new access token and a new refresh token and the old refresh token stops working', async function () {
  const { old, res } = store(this).state.refreshed;
  assert.equal(res.status, 200, res.text);
  const t = res.json();
  assert.ok(t.access_token && t.refresh_token);
  assert.notEqual(t.refresh_token, old);
  const again = await refreshGrant(old);
  assert.equal(again.status, 400, again.text);
  assert.equal(again.json().error, 'invalid_grant');
});

Given('the client has refreshed once', async function () {
  const a = account(this);
  const res = await refreshGrant(a.refresh);
  assert.equal(res.status, 200, res.text);
  store(this).state.rotated = a.refresh;
  const t = res.json();
  a.refresh = t.refresh_token;
  a.token = t.access_token;
});

When('a rotated refresh token is presented again', async function () {
  store(this).res = await refreshGrant(store(this).state.rotated);
});

Then('the store answers {string} and revokes all tokens in that family', async function (error) {
  const res = store(this).res;
  assert.equal(res.status, 400, res.text);
  assert.equal(res.json().error, error);
  const a = account(this);
  const family = await refreshGrant(a.refresh);
  assert.equal(family.status, 400, 'the current refresh token of the family still works');
  assert.equal(family.json().error, error);
  const api = await callAs(this, null, 'GET', WIRE.account);
  assert.equal(api.status, 401, 'the current access token of the family still works');
});

When('a client calls a protected endpoint with an expired access token', async function () {
  await callAs(this, null, 'GET', WIRE.account);
});

// ---------------------------------------------------------------- purchase

/** Records the balance and the library before a purchase attempt so "nothing deducted" can be checked. */
async function attempt(world, method, { titleId, key } = {}) {
  const s = store(world);
  const title = titleId ?? (await creditEligibleTitles())[0].id;
  const before = await balanceOf(world, null);
  const res = await buy(world, null, title, { method, key });
  s.state.attempt = { titleId: title, before: before.credits, res };
  s.res = res;
  return s.state.attempt;
}

/** Title ids in the signed-in account's library, read through the library endpoint (all pages). */
async function libraryTitleIds(world) {
  const ids = [];
  let path = `${WIRE.library}?limit=50`;
  for (;;) {
    const res = await callAs(world, null, 'GET', path);
    assert.equal(res.status, 200, `library answered ${res.status}: ${res.text}`);
    const body = res.json();
    ids.push(...body.items.map((i) => i.titleId));
    if (!body.nextPage) return ids;
    path = `${WIRE.library}?limit=50&pageToken=${encodeURIComponent(body.nextPage)}`;
  }
}

When('an account with {int} credits buys a credit-eligible title with method {string}', async function (credits, method) {
  assert.equal((await balanceOf(this, null)).credits, credits);
  await attempt(this, method);
});

When('an account with {int} credits buys with method {string}', async function (credits, method) {
  assert.equal((await balanceOf(this, null)).credits, credits);
  await attempt(this, method);
});

When('a client buys a title with method {string}', async function (method) {
  await attempt(this, method);
});

Then('the balance becomes {int} and the title is owned', async function (balance) {
  const { res, titleId } = store(this).state.attempt;
  assert.ok([200, 201].includes(res.status), `purchase answered ${res.status}: ${res.text}`);
  const after = await balanceOf(this, null);
  assert.equal(after.credits, balance);
  assert.ok((await libraryTitleIds(this)).includes(titleId), 'the title is not in the library');
});

Then('the store answers {int} with {string}, nothing is deducted and the title is not owned', async function (status, code) {
  const { res, before, titleId } = store(this).state.attempt;
  assert.equal(res.status, status, res.text.slice(0, 300));
  assert.equal(res.json().error, code);
  const after = await balanceOf(this, null);
  assert.equal(after.credits, before, 'credits were deducted');
  assert.ok(!(await libraryTitleIds(this)).includes(titleId), 'the title is in the library');
});

When('the same idempotency key is sent twice', async function () {
  const s = store(this);
  const title = (await creditEligibleTitles())[0].id;
  const before = (await balanceOf(this, null)).credits;
  const key = 'idem-' + Date.now();
  const first = await buy(this, null, title, { key });
  const second = await buy(this, null, title, { key });
  s.state.idem = { first, second, before };
});

Then('the second response returns the first purchase and the balance is deducted once', async function () {
  const { first, second, before } = store(this).state.idem;
  assert.ok([200, 201].includes(first.status), first.text);
  assert.ok([200, 201].includes(second.status), second.text);
  assert.equal(second.json().id, first.json().id);
  assert.equal((await balanceOf(this, null)).credits, before - 1);
});

When('an account buys a title it already owns', async function () {
  const owned = account(this).bought.at(-1);
  await attempt(this, 'credit', { titleId: owned.titleId });
});

Then('the store answers {int} with {string} and charges nothing', async function (status, code) {
  const { res, before } = store(this).state.attempt;
  assert.equal(res.status, status, res.text.slice(0, 300));
  assert.equal(res.json().error, code);
  assert.equal((await balanceOf(this, null)).credits, before, 'credits were deducted');
});

// ---------------------------------------------------------------- library

Then('the library lists exactly those two and the account owned count is 2', async function () {
  const a = account(this);
  const res = await callAs(this, null, 'GET', WIRE.library);
  assert.equal(res.status, 200, res.text);
  const items = res.json().items;
  assert.deepEqual(items.map((i) => i.titleId).sort(), a.bought.map((b) => b.titleId).sort());
  for (const i of items) assert.ok(!Number.isNaN(Date.parse(i.purchasedAt)), `no purchase date on ${i.titleId}`);
  assert.equal((await balanceOf(this, null)).ownedCount, 2);
});

When('an account requests the licence for a title it has not bought', async function () {
  const title = (await creditEligibleTitles())[0].id;
  await callAs(this, null, 'GET', `${WIRE.titles}/${encodeURIComponent(title)}/licence`);
});

When("account {string} requests account {string}'s purchase by id", async function (requester, owner) {
  const { name, purchase } = store(this).state.purchaseOf;
  assert.equal(name, owner);
  await callAs(this, requester, 'GET', `${WIRE.purchases}/${encodeURIComponent(purchase.id)}`);
});

// ---------------------------------------------------------------- licence and downloads

async function firstOwned(world, name) {
  const s = store(world);
  const a = account(world, name);
  const titleId = a.bought.at(-1)?.titleId ?? s.titleId;
  const licence = await fetchLicence(world, a.username, titleId);
  return { a, titleId, licence };
}

When('a client downloads a file with its signed URL and decrypts it with the purchase key and IV', async function () {
  const { titleId, licence } = await firstOwned(this, null);
  const file = licence.files[0];
  const res = await downloadFile(file);
  assert.equal(res.status, 200, res.text.slice(0, 200));
  store(this).state.download = { titleId, file, ciphertext: res.body, plain: decrypt(res.body, licence.key, file.iv) };
});

Then("the result is the original audio and matches the catalogue's chapter", async function () {
  const { titleId, file, ciphertext, plain } = store(this).state.download;
  assert.equal(ciphertext.length, file.sizeBytes);
  assert.equal(sha256(ciphertext), file.sha256);
  const chapters = await catalogueChapters(titleId);
  assert.equal(sha256(plain), chapters[0].audioSha256);
});

When('two accounts buy the same title', async function () {
  const s = store(this);
  const title = (await creditEligibleTitles())[0].id;
  const out = [];
  for (const name of ['reader', 'other']) {
    const res = await buy(this, name, title);
    assert.ok([200, 201].includes(res.status), res.text);
    account(this, name).bought.push({ titleId: title, purchase: res.json() });
    const licence = await fetchLicence(this, name, title);
    const file = await downloadFile(licence.files[0]);
    assert.equal(file.status, 200, file.text.slice(0, 200));
    out.push({ licence, ciphertext: file.body, iv: licence.files[0].iv });
  }
  s.state.pair = { title, out };
});

Then('their encrypted files differ and each key decrypts only its own', async function () {
  const { title, out } = store(this).state.pair;
  const [a, b] = out;
  assert.ok(!a.ciphertext.equals(b.ciphertext), 'both purchases produced identical ciphertext');
  assert.notEqual(a.licence.key, b.licence.key);
  const original = (await catalogueChapters(title))[0].audioSha256;
  assert.equal(sha256(decrypt(a.ciphertext, a.licence.key, a.iv)), original);
  assert.equal(sha256(decrypt(b.ciphertext, b.licence.key, b.iv)), original);
  assert.notEqual(sha256(decrypt(b.ciphertext, a.licence.key, b.iv)), original, "A's key decrypts B's file");
  assert.notEqual(sha256(decrypt(a.ciphertext, b.licence.key, a.iv)), original, "B's key decrypts A's file");
});

When('a client uses a download URL after it expired', { timeout: WAIT_MS }, async function () {
  const { licence } = await firstOwned(this, null);
  await sleep((store(this).state.urlTtl + 1.5) * 1000);
  store(this).res = await downloadFile(licence.files[0]);
});

When('a client requests the licence again after URLs expired', { timeout: WAIT_MS }, async function () {
  const s = store(this);
  const { titleId, licence } = await firstOwned(this, null);
  await sleep((s.state.urlTtl + 1.5) * 1000);
  s.state.licences = { first: licence, second: await fetchLicence(this, null, titleId) };
});

Then('it receives fresh URLs for the same key and IVs', async function () {
  const { first, second } = store(this).state.licences;
  assert.equal(second.key, first.key);
  assert.deepEqual(second.files.map((f) => f.iv), first.files.map((f) => f.iv));
  assert.notEqual(second.files[0].url, first.files[0].url, 'the URL was not refreshed');
  const res = await downloadFile(second.files[0], { headers: { range: 'bytes=0-15' } });
  assert.ok([200, 206].includes(res.status), `the fresh URL answered ${res.status}`);
});

When('a client requests bytes from the middle of an encrypted file', async function () {
  const { licence } = await firstOwned(this, null);
  const file = licence.files[0];
  const full = await downloadFile(file);
  assert.equal(full.status, 200, full.text.slice(0, 200));
  const start = Math.floor(file.sizeBytes / 2);
  const end = Math.min(start + 99, file.sizeBytes - 1);
  const res = await downloadFile(file, { headers: { range: `bytes=${start}-${end}` } });
  store(this).res = res;
  store(this).state.range = { file, full: full.body, start, end };
});

Then('the store answers 206 with exactly that range', function () {
  const { res, state } = store(this);
  const { file, full, start, end } = state.range;
  assert.equal(res.status, 206, res.text.slice(0, 200));
  assert.equal(res.headers['content-range'], `bytes ${start}-${end}/${file.sizeBytes}`);
  assert.equal(res.body.length, end - start + 1);
  assert.ok(res.body.equals(full.subarray(start, end + 1)), 'range bytes differ from the same bytes of the full file');
});

When('an entitled client requests the licence', async function () {
  await firstOwned(this, null);
});

Then('it receives the key, per-file IVs, file URLs, sizes, digests and expiry', function () {
  const res = store(this).res;
  assert.equal(res.status, 200);
  const l = res.json();
  assert.equal(l.scheme, 'aes-256-ctr');
  assert.equal(Buffer.from(l.key, 'base64').length, 32, 'key must be 32 base64-encoded bytes');
  assert.ok(Array.isArray(l.files) && l.files.length > 0, 'no files in the licence');
  for (const f of l.files) {
    assert.equal(Buffer.from(f.iv, 'base64').length, 16, 'per-file IV must be 16 bytes');
    assert.ok(typeof f.url === 'string' && f.url.length > 0, 'file without a URL');
    assert.ok(Number.isInteger(f.sizeBytes) && f.sizeBytes > 0, 'file without a size');
    assert.match(f.sha256, /^[0-9a-f]{64}$/);
  }
  assert.ok(Date.parse(l.expiresAt) > Date.now(), 'expiry is missing or already past');
});

When("the service's logs are inspected after licence requests", function () {
  store(this).state.logs = readServiceLogs();
});

Then('no log line contains key material', function () {
  const { logs } = store(this).state;
  assert.ok(logs.trim().length > 0, 'the service wrote no logs at all, so the check would be vacuous');
  const keys = [...store(this).licences.values()].map((l) => Buffer.from(l.key, 'base64'));
  assert.ok(keys.length > 0, 'no licence key was recorded');
  for (const key of keys) {
    for (const form of [key.toString('base64'), key.toString('base64url'), key.toString('hex'), key.toString('base64').replace(/=+$/, '')]) {
      assert.ok(!logs.includes(form), 'a log line contains key material');
    }
  }
});

// ---------------------------------------------------------------- faults and reset

When('a test enables 429 with {string} for account {string}', async function (header, name) {
  const m = /^Retry-After:\s*(\d+)$/.exec(header);
  assert.ok(m, `expected "Retry-After: <seconds>", got ${header}`);
  await enableFault('rate-limit', name, { retryAfterSeconds: Number(m[1]) });
  store(this).state.retryAfter = m[1];
});

Then("that account's API calls answer 429 with that header until the fault is cleared", async function () {
  const { retryAfter } = store(this).state;
  const name = store(this).current;
  for (let i = 0; i < 2; i++) {
    const res = await callAs(this, null, 'GET', WIRE.account);
    assert.equal(res.status, 429, res.text.slice(0, 200));
    assert.equal(res.headers['retry-after'], retryAfter);
  }
  await clearFaults(name);
  const after = await callAs(this, null, 'GET', WIRE.account);
  assert.equal(after.status, 200, `still ${after.status} after the fault was cleared`);
});

When('the corrupt-file fault is enabled and a client downloads the file', async function () {
  const { licence } = await firstOwned(this, null);
  const file = licence.files[0];
  const res = await downloadFile(file);
  assert.equal(res.status, 200, res.text.slice(0, 200));
  store(this).state.corrupt = { file, bytes: res.body };
});

Then('the bytes do not match the digest delivered by the licence', function () {
  const { file, bytes } = store(this).state.corrupt;
  assert.notEqual(sha256(bytes), file.sha256);
});

When('a test calls reset after purchases and faults', async function () {
  await resetService();
});

Then('balances, ownership and faults return to the seed state', async function () {
  // A reset may drop sessions, so sign in again: it must work and show the seed state.
  await signIn(this, 'reader');
  const summary = await callAs(this, null, 'GET', WIRE.account);
  assert.equal(summary.status, 200, `account answered ${summary.status}: faults are still on? ${summary.text.slice(0, 200)}`);
  assert.equal(summary.json().credits, SEED.accounts.reader.credits);
  assert.equal(summary.json().ownedCount, 0);
  const library = await callAs(this, null, 'GET', WIRE.library);
  assert.equal(library.status, 200);
  assert.deepEqual(library.json().items, []);
});

When('a client calls the admin interface without the control token', async function () {
  store(this).res = await request('POST', WIRE.adminReset);
});

// ---------------------------------------------------------------- plugin package

async function installFrom(world, path) {
  store(world).res = await get(world, path);
}

When('an open-flavour development build installs from {string}', async function (path) {
  await installFrom(this, path);
});

When('a development build installs from {string}', async function (path) {
  await installFrom(this, path);
});

Then('the package downloads, its hash and development signature verify, and the consent screen shows it as unverified', function () {
  const res = store(this).res;
  assert.equal(res.status, 200, res.text.slice(0, 200));
  assert.equal(res.body.subarray(0, 4).toString('latin1'), 'PK\x03\x04', 'not a zip archive');
  // Hash and signature are checked by the SDK's own verifier (REF-10x); the app's consent screen
  // is rendered from the same trust result, which for a development key is "unverified".
  sdk(this);
  writeFileSync(join(this.repoDir, 'org.golpo.mockstore.golpo'), res.body);
  runCli(this, 'golpo-plugin verify org.golpo.mockstore.golpo');
  this.assertExitCode(0);
  this.assertOutputContains('unverified');
});

Then('the bundle and signature beside it are found and the consent screen is shown', async function () {
  const manifestRes = store(this).res;
  assert.equal(manifestRes.status, 200, manifestRes.text.slice(0, 200));
  const manifest = manifestRes.json();
  const bundleName = manifest.bundle?.file;
  assert.ok(bundleName && !/[/\\]/.test(bundleName), 'manifest names no plain bundle file');
  const base = '/plugins/org.golpo.mockstore/';
  const bundle = await request('GET', base + bundleName);
  assert.equal(bundle.status, 200, `bundle answered ${bundle.status}`);
  assert.equal(sha256(bundle.body), manifest.bundle.sha256, 'bundle hash differs from the manifest');
  const signature = await request('GET', base + 'signature');
  assert.equal(signature.status, 200, `signature answered ${signature.status}`);
  assert.ok(signature.body.length > 0, 'empty signature');
});

// ---------------------------------------------------------------- TLS and reachability

const DEV_HOST = 'mock-store.golpo.test';

function devUrl(path) {
  const base = new URL(config().url);
  assert.equal(base.protocol, 'https:', `the mock store must be reached over HTTPS, MOCK_STORE_URL is ${config().url}`);
  return `https://${DEV_HOST}${base.port ? `:${base.port}` : ''}${path}`;
}

function assertDevCa() {
  assert.ok(existsSync(config().caPath), `development CA ${config().caPath} does not exist (tools/mock-store/pki/gen.sh)`);
}

When('a debug build with the development mapping calls the store host name', async function () {
  assertDevCa();
  store(this).res = await request('GET', devUrl(WIRE.health));
});

Then('the request reaches the container over TLS validated against the development CA', function () {
  assert.ok(store(this).res.status >= 200 && store(this).res.status < 300);
});

When('a development build on the Android emulator downloads a licensed file from {string}', async function (host) {
  assertDevCa();
  const { licence } = await firstOwned(this, null);
  const file = licence.files[0];
  const url = new URL(file.url, config().url);
  assert.equal(url.hostname, host, `licence URLs must name ${host}`);
  const res = await request('GET', url.href);
  store(this).res = res;
  store(this).state.download = { file };
});

Then('the native download engine connects over TLS validated against the development CA', function () {
  const { res, state } = store(this);
  assert.equal(res.status, 200);
  assert.equal(sha256(res.body), state.download.file.sha256);
});

When("a development build opens the mock store's sign-in page on the emulator or simulator", async function () {
  assertDevCa();
  const { challenge } = newPkce();
  store(this).res = await request('GET', devUrl(`${WIRE.authorize}?${authorizeQuery({ challenge })}`));
});

Then('the page loads over TLS without a certificate warning', function () {
  const res = store(this).res;
  assert.equal(res.status, 200);
  assert.match(res.headers['content-type'] ?? '', /text\/html/);
});

When("a release build's plugin fetches the mock store host name in the same environment", async function () {
  // A release build does not carry the development CA: same address mapping, default trust only.
  try {
    store(this).state.release = { res: await request('GET', devUrl(WIRE.health), { trustDevCa: false }) };
  } catch (error) {
    store(this).state.release = { error };
  }
});

const UNTRUSTED = ['UNABLE_TO_VERIFY_LEAF_SIGNATURE', 'SELF_SIGNED_CERT_IN_CHAIN', 'DEPTH_ZERO_SELF_SIGNED_CERT', 'UNABLE_TO_GET_ISSUER_CERT_LOCALLY'];

Then('the host refuses the connection, either with {string} or as an untrusted certificate', function (hostError) {
  const { res, error } = store(this).state.release;
  assert.ok(!res, `a release-style client was served (status ${res?.status}) without trusting the development CA`);
  assert.ok(
    UNTRUSTED.includes(error.code),
    `expected an untrusted certificate (or ${hostError}), got ${error.code ?? error.message}: is the service running over TLS?`,
  );
});
