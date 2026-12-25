import { Given, When, Then } from '@cucumber/cucumber';
import { createHash } from 'node:crypto';
import { existsSync, mkdirSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { spawnSync } from 'node:child_process';
import assert from 'node:assert/strict';
import {
  ALLOWED_HOSTS,
  CASES,
  CLIENT_ID,
  PLUGIN_DIR,
  PLUGIN_ID,
  STORE_HOST,
  TITLES,
  WIRE,
  assertRejected,
  assertResolved,
  callEntry,
  caseOf,
  confirmationToken,
  drive,
  isPath,
  lastCallRequests,
  loadPlugin,
  logsText,
  ms,
  recordedJson,
  requests,
  secretsOf,
  sessionOf,
  signInAs,
  titleId,
} from '../support/mock-store-plugin.js';
import { repoRoot, request as storeRequest, requireService } from '../support/mock-store.js';
import { requireCli } from '../support/sdk.js';

// Steps of the @plugin-mock-store scenarios (task REF-501). Every step really drives the reference plugin
// org.golpo.mockstore through the plugin SDK's harness (see ../support/mock-store-plugin.js for the plugin
// location, the build, the sign-in script, the fixture inputs and CASES, the per-scenario inputs): with no
// plugin under plugins/org.golpo.mockstore they fail with "mock store plugin not found", which is why the
// scenarios are deferred (@wip @REF-5xx) until the plugin tasks make them pass (REF-516 removes the last
// tags). The journey scenarios (@e2e, REF-601) are not here. Patterns are regular expressions because
// several texts hold braces and quotes. This is the plugin; the mock store service has its own steps.

const cli = (args, options = {}) => spawnSync(process.execPath, [requireCli(), ...args], { encoding: 'utf8', ...options });
const text = (r) => `${r.stdout}${r.stderr}`;
const callbackUrl = (s) => s.sdk.signInCallbackUrl(PLUGIN_ID, 'store');
const sha256b64url = (v) => createHash('sha256').update(v).digest('base64url');
const FORM = { 'content-type': 'application/x-www-form-urlencoded' };

const PRICE_WORDS = /price|cost|amount|currency|money|\busd\b|\beur\b|\bgbp\b|cents|\bpaid\b/i; // word bounds: the key sampleUrl holds "eur"
/** Asserts no object key or string value anywhere in `value` talks about a price. */
function assertNoPrice(value, where = 'result') {
  const walk = (v, path) => {
    if (Array.isArray(v)) v.forEach((x, i) => walk(x, `${path}[${i}]`));
    else if (v !== null && typeof v === 'object') {
      for (const [k, x] of Object.entries(v)) {
        assert.doesNotMatch(k, PRICE_WORDS, `${path}.${k} looks like a price`);
        walk(x, `${path}.${k}`);
      }
    }
  };
  walk(value, where);
}

const purchaseRequests = (s) => requests(s).filter((r) => r.method === 'POST' && isPath(r, WIRE.purchases));
const refreshRequests = (s) => requests(s).filter((r) => r.method === 'POST' && isPath(r, WIRE.token) && r.form?.grant_type === 'refresh_token');
const licenceRequests = (s) => requests(s).filter((r) => /^\/v1\/titles\/[^/]+\/licence$/.test(r.path));
const isCredit = (a) => typeof a === 'object' && a !== null && Object.keys(a).length === 1 && a.credits === 1;

/** Starts a sign-in that the test does not expect to succeed (cancel or rejected exchange). */
async function startSignIn(world, outcome) {
  const s = ms(world);
  const { session } = caseOf(world);
  s.sessions.add(session);
  s.session = sessionOf(session);
  s.script = outcome === 'cancel' ? { outcome } : { outcome, code: s.session.code };
  await callEntry(world, 'signIn', []);
}

// ---------------------------------------------------------------- shared setup

Given(/^the mock store plugin is loaded on the harness$/, async function () {
  await loadPlugin(this);
});

// ---------------------------------------------------------------- package, permissions, distribution

/** Packs the built plugin unsigned in the scratch copy and returns the path. */
function packScratch(s) {
  const out = join(s.dir, 'org.golpo.mockstore.golpo');
  const packed = cli(['pack', s.dir, '--out', out, '--allow-unsigned']);
  assert.equal(packed.status, 0, `golpo-plugin pack:\n${text(packed)}`);
  return out;
}

When(/^the package is validated by the app and the SDK$/, function () {
  const s = ms(this);
  // The SDK's verdict on the manifest; the app's installer is represented by `verify`, which applies the app's
  // package rules to the packed plugin (the Dart side has its own tests).
  s.validated = cli(['validate', s.dir]);
  s.packagePath = packScratch(s);
  s.verified = cli(['verify', s.packagePath, '--allow-unsigned']);
});

Then(/^both accept it with capabilities search, source and account and secure storage declared$/, function () {
  const s = ms(this);
  assert.equal(s.validated.status, 0, `golpo-plugin validate:\n${text(s.validated)}`);
  assert.equal(s.verified.status, 0, `golpo-plugin verify:\n${text(s.verified)}`);
  const m = s.manifest;
  assert.equal(m.id, PLUGIN_ID);
  assert.deepEqual([...m.capabilities].sort(), ['account', 'search', 'source']);
  assert.deepEqual(m.permissions.network, ALLOWED_HOSTS);
  assert.deepEqual(m.permissions.signIn, ALLOWED_HOSTS);
  assert.equal(m.permissions.secureStorage, true);
  assert.ok(s.mock.members.includes('secureStorage.get') && s.mock.members.includes('auth.openSignIn'), 'secure storage and sign-in are granted');
});

When(/^a release build lists bundled plugins$/, function () {
  const s = ms(this);
  // `make bundle-plugins RELEASE=1` with GOLPO_BUNDLE_OUT_DIR (tools/bundle-plugins.sh) writes the release bundle set to a scratch folder.
  s.out = join(this.repoDir, 'release-bundles');
  mkdirSync(s.out, { recursive: true });
  s.bundled = spawnSync('make', ['bundle-plugins', 'RELEASE=1'], {
    cwd: repoRoot,
    encoding: 'utf8',
    env: { ...process.env, GOLPO_BUNDLE_OUT_DIR: s.out },
  });
});

Then(/^the mock store plugin is absent$/, function () {
  const s = ms(this);
  assert.ok(existsSync(join(PLUGIN_DIR, 'manifest.json')), 'the plugin exists, so its absence from the release set is a decision, not an accident');
  assert.equal(s.bundled.status, 0, `make bundle-plugins RELEASE=1:\n${text(s.bundled)}`);
  assert.doesNotMatch(text(s.bundled), /org\.golpo\.mockstore/, 'the release bundling output names the mock store plugin');
  const listing = spawnSync('find', [s.out, '-type', 'f'], { encoding: 'utf8' }).stdout;
  assert.doesNotMatch(listing, /org\.golpo\.mockstore/, `the release bundle set holds the mock store plugin:\n${listing}`);
  assert.ok(listing.trim().length > 0, 'the release bundle set is not empty (it holds the first-party plugins)');
});

When(/^an open-flavour development build installs the plugin from the mock store's package link$/, async function () {
  const s = ms(this);
  await requireService();
  // The link is https://mock-store.golpo.test/plugins/org.golpo.mockstore.golpo (REF-515 serves it from the service).
  s.download = await storeRequest('GET', `/plugins/${PLUGIN_ID}.golpo`);
  assert.equal(s.download.status, 200, `the mock store serves no package at /plugins/${PLUGIN_ID}.golpo: ${s.download.text.slice(0, 200)}`);
  s.packagePath = join(this.repoDir, 'downloaded.golpo');
  writeFileSync(s.packagePath, s.download.body);
  s.verified = cli(['verify', s.packagePath, '--allow-unsigned']);
});

Then(
  /^the consent sheet shows the domain, the sign-in domain, secure storage access, the unverified trust level and the strong account warning, and installation succeeds after the risk tick$/,
  function () {
    const s = ms(this);
    // What the consent sheet derives from the package: the manifest's own declarations, and the trust level from the signature.
    const m = s.manifest;
    assert.deepEqual(m.permissions.network, [STORE_HOST], 'the network domain');
    assert.deepEqual(m.permissions.signIn, [STORE_HOST], 'the sign-in domain');
    assert.equal(m.permissions.secureStorage, true, 'secure storage access');
    assert.ok(m.capabilities.includes('account'), 'an account plugin gets the strong account warning');
    // Unverified: the package is not one of the app's bundled first-party plugins.
    assert.ok(!existsSync(join(repoRoot, 'app/assets/plugins', `${PLUGIN_ID}.golpo`)), 'the plugin must not be bundled as first-party');
    // The risk tick is `--allow-unsigned` / the unverified acceptance: the downloaded package is installable with it.
    assert.equal(s.verified.status, 0, `golpo-plugin verify --allow-unsigned of the served package:\n${text(s.verified)}`);
    assert.match(text(s.verified), new RegExp(PLUGIN_ID.replaceAll('.', '\\.')));
  },
);

// ---------------------------------------------------------------- sign in

When(/^the user completes the store's sign-in page$/, async function () {
  await drive(this);
  await callEntry(this, 'getAccount', []);
});

Then(/^the plugin stores access and refresh tokens in secure storage and getAccount reports signedIn: true$/, function () {
  const s = ms(this);
  const t = s.session;
  const account = assertResolved(this);
  assert.equal(account.signedIn, true);
  // The authorization request: code flow, this client, the host's callback address, state, PKCE S256.
  const a = s.authorize.params;
  assert.equal(s.authorize.url.hostname, STORE_HOST);
  assert.equal(a.response_type, 'code');
  assert.equal(a.client_id, CLIENT_ID);
  assert.equal(a.redirect_uri, callbackUrl(s), 'the redirect address is host.auth.callbackUrl');
  assert.ok(a.state && a.state.length >= 8, 'an unguessable state');
  assert.equal(a.code_challenge_method, 'S256');
  assert.match(a.code_challenge, /^[A-Za-z0-9_-]{43}$/);
  // The exchange: the code, the same redirect address and the verifier that hashes to the challenge.
  const exchange = requests(s).filter((r) => r.method === 'POST' && isPath(r, WIRE.token) && r.form?.grant_type === 'authorization_code');
  assert.equal(exchange.length, 1, 'one code exchange');
  const f = exchange[0].form;
  assert.equal(f.code, t.code);
  assert.equal(f.redirect_uri, callbackUrl(s));
  assert.equal(f.client_id, CLIENT_ID);
  assert.match(f.code_verifier, /^[A-Za-z0-9\-._~]{43,128}$/, 'a PKCE verifier');
  assert.equal(sha256b64url(f.code_verifier), a.code_challenge, 'the challenge is S256 of the verifier');
  // Tokens only in secure storage (assertCallRules proves they are in no URL, log, setting or host.storage).
  const stored = Object.values(secretsOf(s));
  assert.ok(stored.some((v) => v.includes(t.access)), 'the access token is in secure storage');
  assert.ok(stored.some((v) => v.includes(t.refresh)), 'the refresh token is in secure storage');
  // The plugin never sees the username or password.
  const all = JSON.stringify(requests(s).map((r) => [r.raw, r.body, r.headers]));
  assert.doesNotMatch(all, /password|username|golpo-test-password/i, 'a credential reached the plugin or its requests');
  assert.deepEqual(s.signInCalls.length, 1, 'one sign-in sheet');
});

When(/^the user closes the sign-in sheet$/, async function () {
  await startSignIn(this, 'cancel');
});

Then(/^signIn rejects with "([^"]+)" reason "([^"]+)" and nothing is stored$/, function (code, reason) {
  const s = ms(this);
  assertRejected(this, code, reason);
  assert.deepEqual(secretsOf(s), {}, 'secure storage is empty');
  assert.deepEqual(s.mock.storage.snapshot(), {}, 'host.storage is empty');
  if (reason === 'cancelled') assert.equal(requests(s).filter((r) => isPath(r, '/oauth')).length, 0, 'no token request after the sheet was closed');
});

Then(/^signIn rejects with "([^"]+)" with the detail in its message and nothing is stored$/, function (code) {
  const s = ms(this);
  assertRejected(this, code, null);
  // The host's reasons are not extended (decision of 2026-12-15): the detail is in the message, never a secret.
  const message = String(s.error.fault.thrown?.message ?? s.error.fault.detail);
  assert.ok(message.length > 0, 'the message carries the detail');
  assert.ok(!message.includes(s.session.code) && !message.includes(s.session.access) && !message.includes(s.session.refresh), 'no code or token in the message');
  assert.deepEqual(secretsOf(s), {}, 'secure storage is empty');
  assert.deepEqual(s.mock.storage.snapshot(), {}, 'host.storage is empty');
});

When(/^the installed, unverified plugin starts a sign-in$/, async function () {
  await startSignIn(this, 'complete');
});

Then(/^the host's warning naming "([^"]+)" is shown before the store's sign-in page loads$/, function (domain) {
  const s = ms(this);
  // The warning is the host's (host API 3.6): it names the registrable domain of the url the plugin passes to
  // openSignIn and shows before any page loads. What the plugin controls, and so what is checked: it calls
  // openSignIn once with that domain, never loads the store's sign-in page itself, and is not a first-party plugin.
  assert.equal(s.signInCalls.length, 1, 'exactly one openSignIn call');
  assert.equal(s.authorize.url.hostname, domain, 'the sign-in url is on the domain the warning names');
  assert.ok(s.manifest.permissions.signIn.includes(domain));
  assert.ok(!requests(s).some((r) => isPath(r, '/oauth/authorize')), 'the plugin must open the sign-in page only through host.auth.openSignIn');
  const first = s.mock.calls.findIndex((c) => c.member === 'auth.openSignIn');
  assert.ok(first >= 0, 'openSignIn was called');
  assert.ok(!s.mock.calls.slice(0, first).some((c) => c.member === 'fetch' && String(c.args[0]).includes('/oauth/')), 'no token request before the sheet');
  assert.ok(!existsSync(join(repoRoot, 'app/assets/plugins', `${PLUGIN_ID}.golpo`)), 'the plugin is not bundled first-party, so the host warns');
});

When(/^the token endpoint answers invalid_grant$/, async function () {
  await startSignIn(this, 'complete');
});

// ---------------------------------------------------------------- token refresh

When(/^getAccount is called after the access token expired$/, async function () {
  await drive(this);
});

Then(/^the plugin refreshes, stores the new tokens and returns the account without the host seeing an error$/, function () {
  const s = ms(this);
  const t = s.session;
  const account = assertResolved(this);
  assert.equal(account.signedIn, true);
  const refreshes = refreshRequests(s);
  assert.equal(refreshes.length, 1, 'one refresh request');
  assert.equal(refreshes[0].form.refresh_token, t.refresh);
  assert.equal(refreshes[0].form.client_id, CLIENT_ID);
  const stored = Object.values(secretsOf(s));
  assert.ok(stored.some((v) => v.includes(t.access2)) && stored.some((v) => v.includes(t.refresh2)), 'the new tokens are stored');
  assert.ok(!stored.includes(t.refresh), 'the rotated-out refresh token is gone'); // exact: the new token name extends the old one
  // The rotated refresh token is stored before the new access token is first used.
  const calls = s.mock.calls;
  const stored2 = calls.findIndex((c) => c.member === 'secureStorage.set' && String(c.args[1]).includes(t.refresh2));
  const used = calls.findIndex((c) => c.member === 'fetch' && JSON.stringify(c.args[1]?.headers ?? {}).includes(t.access2));
  assert.ok(stored2 >= 0 && used >= 0, 'the new tokens were stored and used');
  assert.ok(stored2 < used, 'the rotated refresh token is persisted before the new access token is used');
});

When(/^the refresh answers invalid_grant$/, async function () {
  await drive(this);
});

Then(/^the plugin clears its tokens and rejects with "auth-required" and the host shows "Sign in again"$/, async function () {
  const s = ms(this);
  assertRejected(this, 'auth-required'); // the code the host turns into "Sign in again"
  assert.deepEqual(secretsOf(s), {}, 'every token is cleared');
  assert.equal(refreshRequests(s).length, 1, 'one refresh request');
  await callEntry(this, 'getAccount', []);
  assert.deepEqual(assertResolved(this), { signedIn: false }, 'with no tokens left the account is signed out');
});

When(/^two entry-point calls find the token expired at the same time$/, async function () {
  const s = ms(this);
  // The harness (like the app) runs one call at a time per plugin, so the burst is the plugin's own: getDetails makes
  // several authenticated requests at once (title, account, library), then a second call follows.
  await drive(this);
  s.burst = [{ entry: 'getDetails', error: s.error, result: s.result }];
  await callEntry(this, 'getAccount', []);
  s.burst.push({ entry: 'getAccount', error: s.error, result: s.result });
});

Then(/^only one refresh request is sent and both calls succeed$/, function () {
  const s = ms(this);
  for (const b of s.burst) assert.ok(!b.error && b.result !== undefined, `${b.entry} failed: ${b.error?.code} ${b.error?.reason}`);
  assert.equal(refreshRequests(s).length, 1, 'only one refresh request');
});

// ---------------------------------------------------------------- account

When(/^the seeded user with 3 credits and 2 owned titles is signed in$/, async function () {
  await drive(this);
  await callEntry(this, 'getAccount', []);
});

Then(/^getAccount returns that name, creditBalance: 3 and ownedCount: 2$/, function () {
  const s = ms(this);
  const c = caseOf(this);
  const store = recordedJson(s, { path: WIRE.account, bearer: s.session.access });
  assert.deepEqual(assertResolved(this), { signedIn: true, displayName: store.displayName, creditBalance: c.credits, ownedCount: c.owned });
  assert.equal(store.credits, 3);
  assert.equal(store.ownedCount, 2);
});

When(/^no tokens are stored$/, async function () {
  const s = ms(this);
  assert.deepEqual(secretsOf(s), {}, 'a new plugin holds no tokens');
  await drive(this);
});

Then(/^getAccount resolves \{ signedIn: false \} and sends no request$/, function () {
  const s = ms(this);
  assert.deepEqual(assertResolved(this), { signedIn: false });
  assert.equal(requests(s).length, 0, 'no request was sent');
  assert.equal(s.mock.calls.filter((c) => c.member === 'fetch').length, 0);
});

// ---------------------------------------------------------------- search

When(/^a signed-in user searches and one result is owned, one is credit-eligible and one is not credit-eligible$/, async function () {
  await drive(this);
});

Then(/^the owned and credit-eligible items show "owned" and \{ credits: 1 \} and the other is omitted$/, function () {
  const s = ms(this);
  const page = assertResolved(this);
  const byId = new Map(page.items.map((i) => [i.id, i]));
  assert.equal(byId.get(TITLES.owned)?.availability, 'owned', 'the owned title shows owned');
  assert.deepEqual(byId.get(TITLES.credit)?.availability, { credits: 1 }, 'the credit-eligible title costs one credit');
  assert.ok(!byId.has(TITLES.notEligible), 'the title that is not credit-eligible is omitted');
  for (const i of page.items) assert.ok(i.availability === 'owned' || isCredit(i.availability), `${i.id} shows ${JSON.stringify(i.availability)}`);
  assertNoPrice(page);
  const search = lastCallRequests(s).find((r) => isPath(r, WIRE.titles));
  assert.equal(search.query.marketplace, 'us');
});

When(/^no account is signed in$/, async function () {
  await drive(this);
});

Then(/^search still returns results with credit availability and no price$/, function () {
  const s = ms(this);
  const page = assertResolved(this);
  assert.ok(page.items.length > 0, 'results');
  for (const i of page.items) assert.ok(isCredit(i.availability), `${i.id} shows ${JSON.stringify(i.availability)}: signed out, nothing is owned`);
  assertNoPrice(page);
  assert.ok(!requests(s).some((r) => r.headers.authorization !== undefined), 'no request carries credentials');
  assert.ok(!requests(s).some((r) => isPath(r, WIRE.library)), 'no library request without an account');
});

When(/^the marketplace setting is "([^"]+)"$/, async function (marketplace) {
  assert.equal(caseOf(this).settings.marketplace, marketplace);
  await drive(this);
});

Then(/^the results come from the UK marketplace catalogue and contain no prices$/, function () {
  const s = ms(this);
  const page = assertResolved(this);
  assert.ok(lastCallRequests(s).some((r) => isPath(r, WIRE.titles) && r.query.marketplace === 'uk'), 'the catalogue request names marketplace uk');
  const ids = page.items.map((i) => i.id);
  assert.ok(ids.includes(TITLES.ukOnly), 'a UK-only title is listed');
  assert.ok(!ids.includes(TITLES.credit), 'a US-only title is not listed');
  assertNoPrice(page);
});

// ---------------------------------------------------------------- details

When(/^a signed-in user with credits views a credit-eligible title$/, async function () {
  await drive(this);
});

Then(/^acquireMethods is \["credit"\] and no price is returned$/, function () {
  const d = assertResolved(this);
  assert.equal(d.id, TITLES.credit);
  assert.deepEqual(d.acquireMethods, ['credit']);
  assert.deepEqual(d.availability, { credits: 1 });
  assertNoPrice(d);
});

When(/^the host requests details of a catalogue title$/, async function () {
  await drive(this);
});

Then(/^they include a sampleUrl on "([^"]+)" and the total sizeBytes$/, function (host) {
  const s = ms(this);
  const d = assertResolved(this);
  const sample = new URL(d.sampleUrl);
  assert.equal(sample.protocol, 'https:');
  assert.equal(sample.hostname, host);
  assert.ok(Number.isInteger(d.sizeBytes) && d.sizeBytes > 0, 'a total size');
  // The total of the selected quality (default high) over the store's chapter list.
  const store = recordedJson(s, { path: `${WIRE.titles}/${TITLES.owned}` });
  const quality = s.mock.settings.get('quality');
  assert.equal(d.sizeBytes, store.chapters.reduce((sum, c) => sum + c.audio[quality].sizeBytes, 0), `the sum of the ${quality} chapter sizes`);
  assert.ok(d.chapters.length === store.chapters.length && d.chapters.every((c) => c.title && Number.isInteger(c.durationSeconds)), 'chapters with titles and durations');
  assert.equal(typeof d.description, 'string');
});

When(/^the account has 0 credits$/, async function () {
  await drive(this);
});

Then(/^acquireMethods is empty and no price or purchase route is offered$/, function () {
  const s = ms(this);
  const d = assertResolved(this);
  assert.deepEqual(d.acquireMethods, []);
  assertNoPrice(d);
  assert.ok(!d.acquireMethods.includes('money'), 'no money route');
  assert.equal(purchaseRequests(s).length, 0, 'viewing details never calls the purchase endpoint');
});

When(/^the title is owned$/, async function () {
  await drive(this);
});

Then(/^acquireMethods is empty and availability is "owned"$/, function () {
  const d = assertResolved(this);
  assert.deepEqual(d.acquireMethods, []);
  assert.equal(d.availability, 'owned');
});

// ---------------------------------------------------------------- acquire

async function acquireAs(world, id, method, options, extra = {}) {
  const args = options === undefined ? [titleId(id), method] : [titleId(id), method, options];
  await callEntry(world, 'acquire', args);
  const s = ms(world);
  (s.attempts ??= []).push({ args, error: s.error, result: s.result, ...extra });
}

When(/^the host calls acquire\('(\w+)', 'credit', \{ confirmationToken \}\) with a fresh token$/, async function (id) {
  const c = caseOf(this);
  const s = ms(this);
  await signInAs(this, c.session);
  await acquireAs(this, id, 'credit', { confirmationToken: c.tokens[0] });
  s.token = c.tokens[0];
});

Then(/^one acquisition request is sent with that token as idempotency key and the result is "(owned)"$/, function (status) {
  const s = ms(this);
  assert.deepEqual(assertResolved(this), { status });
  const sent = purchaseRequests(s);
  assert.equal(sent.length, 1, 'one acquisition request');
  assert.equal(sent[0].headers[WIRE.idempotencyHeader], s.token, 'the host token is the idempotency key');
  assert.deepEqual(sent[0].json, { titleId: TITLES.credit, method: 'credit' }, 'a credit purchase of the title and nothing else');
  assert.ok(!requests(s).some((r) => r.json?.method === 'money'), 'no money method is ever requested');
});

When(/^the store answers insufficient-credits$/, async function () {
  const c = caseOf(this);
  await signInAs(this, c.session);
  await acquireAs(this, c.title, 'credit', { confirmationToken: c.tokens[0] });
});

When(/^acquire\('(\w+)', 'money'\) is invoked$/, async function (id) {
  const c = caseOf(this);
  // As the specification writes it (no options), and as the host would send it (with a confirmation).
  await acquireAs(this, id, 'money');
  await acquireAs(this, id, 'money', { confirmationToken: confirmationToken(9) });
  assert.equal(c.title, titleId(id));
});

When(/^acquire is invoked without a confirmation token$/, async function () {
  const c = caseOf(this);
  await acquireAs(this, c.title, 'credit');
  await acquireAs(this, c.title, 'credit', {});
  await acquireAs(this, c.title, 'credit', { confirmationToken: '' });
});

Then(
  /^the mock store plugin rejects with "([^"]+)"(?: reason "([^"]+)")?(?: and retryAfterSeconds (\d+))?( and no reason, the detail in its message| and sends no purchase request| and no title becomes owned| and the host offers acquisition)?$/,
  function (code, reason, retryAfter, tail) {
    const s = ms(this);
    const outcomes = s.attempts?.length ? s.attempts : [{ error: s.error, result: s.result }];
    for (const o of outcomes) {
      s.error = o.error;
      s.result = o.result;
      assertRejected(this, code, reason, retryAfter == null ? {} : { retryAfterSeconds: Number(retryAfter) });
      assert.equal(o.result, undefined, 'no partial result');
    }
    if (tail === ' and no reason, the detail in its message') {
      assert.equal(s.error.fault?.thrown?.reason, undefined, 'a plugin sets no reason here'); // what the plugin threw, not the harness's fault class
      assert.ok(String(s.error.fault?.thrown?.message ?? s.error.fault?.detail ?? '').length > 0, 'the message carries the detail');
    }
    if (tail === ' and sends no purchase request') assert.equal(purchaseRequests(s).length, 0, 'a purchase request was sent');
    if (tail === ' and no title becomes owned') assert.ok(outcomes.every((o) => o.result === undefined), 'a title became owned');
  },
);

// Owner decision of 2026-12-15: no reason beyond cancelled and not-found, so insufficient credits are not-entitled
// with the detail in the message only.
Then(/^the mock store plugin rejects with "([^"]+)" with insufficient credits in its message and no title becomes owned$/, function (code) {
  const s = ms(this);
  const c = caseOf(this);
  assertRejected(this, code);
  assert.equal(s.error.fault?.thrown?.reason, undefined, 'a plugin sets no reason here');
  const message = String(s.error.fault?.thrown?.message ?? s.error.fault?.detail ?? '');
  assert.match(message, /credits/i, 'the message names the insufficient credits');
  for (const t of c.tokens) assert.ok(!message.includes(t) && !String(s.error.fault).includes(t), 'the confirmation token is in the error');
  assert.equal(s.result, undefined, 'a title became owned');
  const sent = purchaseRequests(s);
  assert.equal(sent.length, 1, 'one purchase request, refused by the store');
  assert.equal(sent[0].headers[WIRE.idempotencyHeader], c.tokens[0]);
});

When(/^an acquisition fails with a network error and the host retries with a new token$/, async function () {
  const c = caseOf(this);
  const s = ms(this);
  await signInAs(this, c.session);
  await acquireAs(this, c.title, 'credit', { confirmationToken: c.tokens[0] });
  const first = { requests: lastCallRequests(s) };
  await acquireAs(this, c.title, 'credit', { confirmationToken: c.tokens[1] });
  s.retry = { first, second: { requests: lastCallRequests(s) } };
});

Then(/^the plugin first checks the library and returns "(owned)" without a second charge if the earlier request had succeeded$/, function (status) {
  const s = ms(this);
  const c = caseOf(this);
  const [first, second] = s.attempts;
  assert.equal(first.error?.code, 'network', 'the first attempt failed with a network error');
  assert.deepEqual(second.result, { status }, 'the retry resolves owned');
  const sentFirst = s.retry.first.requests.filter((r) => r.method === 'POST' && isPath(r, WIRE.purchases));
  assert.equal(sentFirst.length, 1);
  assert.equal(sentFirst[0].headers[WIRE.idempotencyHeader], c.tokens[0]);
  const again = s.retry.second.requests;
  assert.ok(again.length > 0 && again[0].method === 'GET' && isPath(again[0], WIRE.library), 'the library is checked first');
  assert.equal(again.filter((r) => r.method === 'POST' && isPath(r, WIRE.purchases)).length, 0, 'no second purchase request');
  assert.equal(purchaseRequests(s).length, 1, 'one charge in total');
});

// ---------------------------------------------------------------- downloads

/** The recorded licence a session's descriptor must be built from. */
const recordedLicence = (s, id, bearer, quality = s.mock.settings.get('quality')) =>
  recordedJson(s, { path: `${WIRE.titles}/${id}/licence`, bearer, query: { quality } });

When(/^the host requests the download of an owned title$/, async function () {
  await drive(this);
});

Then(/^the descriptor carries the files, digests, chapters, key, IVs and expiry$/, function () {
  const s = ms(this);
  const d = assertResolved(this);
  const licence = recordedLicence(s, TITLES.owned, s.session.access);
  assert.equal(d.files.length, licence.files.length, 'one file per chapter');
  d.files.forEach((f, i) => {
    const l = licence.files[i];
    assert.equal(f.url, `https://${STORE_HOST}${l.url}`, 'the licence gives a path on the store; the descriptor an https address');
    assert.equal(new URL(f.url).hostname, STORE_HOST);
    assert.equal(f.sizeBytes, l.sizeBytes);
    assert.match(f.sha256, /^[0-9a-f]{64}$/, 'the digest of the ciphertext');
    assert.equal(f.sha256, String(l.sha256).toLowerCase());
    assert.match(f.mimeType, /^audio\//);
    assert.equal(f.iv, l.iv, 'each file carries its own IV');
  });
  assert.equal(d.chapters.length, d.files.length, 'one chapter per file');
  assert.ok(d.chapters.every((c) => typeof c.title === 'string' && c.title.length > 0));
  assert.equal(d.contentKey.scheme, 'aes-256-ctr');
  assert.equal(d.contentKey.key, licence.key);
  assert.equal(d.contentKey.perFile, true);
  assert.equal(d.contentKey.iv, undefined, 'IVs are per file');
  assert.equal(Buffer.from(d.contentKey.key, 'base64').length, 32);
  assert.equal(Date.parse(d.expiresAt), Date.parse(licence.expiresAt), 'the expiry comes from the licence');
  // The plugin never downloads: no request goes to a file URL.
  const fileUrls = new Set(d.files.map((f) => new URL(f.url).pathname));
  assert.ok(!requests(s).some((r) => fileUrls.has(r.url.pathname)), 'the plugin fetched file bytes');
});

When(/^the store answers not-entitled$/, async function () {
  await drive(this);
});

When(/^a descriptor is produced$/, async function () {
  await drive(this);
});

Then(/^no plugin log entry contains the key or IV values$/, function () {
  const s = ms(this);
  const d = assertResolved(this);
  const licence = recordedLicence(s, TITLES.owned, s.session.access);
  const secrets = [d.contentKey.key, licence.key, ...d.files.map((f) => f.iv), ...licence.files.map((f) => f.iv)];
  assert.ok(secrets.every((v) => typeof v === 'string' && v.length >= 16), 'real key and IV values to look for');
  const logs = logsText(s);
  for (const v of secrets) {
    const forms = [v, Buffer.from(v, 'base64').toString('hex'), Buffer.from(v, 'base64').toString('base64url'), encodeURIComponent(v)];
    for (const form of forms) assert.ok(!logs.includes(form), `a log entry contains key or IV material (${form.slice(0, 4)}...)`);
  }
  assert.doesNotMatch(logs, /redact/i, 'a log entry held a secret that the host had to redact');
});

When(/^the host requests a descriptor for a title whose earlier URLs expired$/, async function () {
  const s = ms(this);
  await drive(this);
  s.first = assertResolved(this);
  s.clock.set(Date.parse(s.first.expiresAt) + 1000);
  await callEntry(this, 'getDownload', caseOf(this).args);
  s.second = assertResolved(this);
});

Then(/^it receives new URLs, the same key and a later expiresAt$/, function () {
  const s = ms(this);
  const { first, second } = s;
  assert.equal(second.files.length, first.files.length);
  second.files.forEach((f, i) => {
    assert.notEqual(f.url, first.files[i].url, `file ${i} has a new URL`);
    assert.equal(f.iv, first.files[i].iv, 'the same IV');
    assert.equal(f.sha256, first.files[i].sha256, 'the same digest');
  });
  assert.equal(second.contentKey.key, first.contentKey.key, 'the same key');
  assert.ok(Date.parse(second.expiresAt) > Date.parse(first.expiresAt), 'a later expiry');
  assert.equal(licenceRequests(s).length, 2, 'the descriptor is not cached beyond its expiry: a second licence was requested');
});

// ---------------------------------------------------------------- sign out

When(/^the user signs out$/, async function () {
  await drive(this);
});

Then(/^the store receives a revoke request and secure storage holds no tokens afterwards$/, async function () {
  const s = ms(this);
  assertResolved(this);
  const revokes = requests(s).filter((r) => r.method === 'POST' && isPath(r, WIRE.revoke));
  assert.equal(revokes.length, 1, 'one revoke request');
  assert.equal(revokes[0].form.token, s.session.refresh, 'the refresh token is revoked');
  assert.deepEqual(secretsOf(s), {}, 'secure storage holds no tokens');
  assert.deepEqual(s.mock.storage.snapshot(), {}, 'no cached account data in host.storage');
  await callEntry(this, 'getAccount', []);
  assert.deepEqual(assertResolved(this), { signedIn: false });
});

When(/^the device is offline$/, async function () {
  await drive(this);
});

Then(/^local tokens are still removed and signOut resolves$/, function () {
  const s = ms(this);
  assertResolved(this);
  assert.deepEqual(secretsOf(s), {}, 'secure storage holds no tokens');
  const revoke = s.mock.calls.filter((c) => c.member === 'fetch' && String(c.args[0]).includes(WIRE.revoke));
  assert.equal(revoke.length, 1, 'a revoke was attempted');
  assert.equal(revoke[0].ok, false, 'and it failed offline');
});

When(/^a revoked refresh token is presented to the store after sign-out$/, async function () {
  const s = ms(this);
  await drive(this);
  s.revoked = s.session.refresh;
  s.presented = await s.mock.fetch.fetch([
    `https://${STORE_HOST}${WIRE.token}`,
    { method: 'POST', headers: FORM, body: new URLSearchParams({ grant_type: 'refresh_token', refresh_token: s.revoked, client_id: CLIENT_ID }).toString() },
  ]);
});

Then(/^the store answers invalid_grant$/, async function () {
  const s = ms(this);
  assert.equal(s.presented.status, 400);
  assert.equal(JSON.parse(s.presented.body).error, 'invalid_grant');
  // And the plugin no longer holds or offers the revoked token.
  await callEntry(this, 'getAccount', []);
  assert.deepEqual(assertResolved(this), { signedIn: false });
  assert.deepEqual(secretsOf(s), {});
});

// ---------------------------------------------------------------- errors

When(/^fault injection makes the store answer 429 with "Retry-After: (\d+)"$/, async function (seconds) {
  assert.equal(Number(seconds), caseOf(this).retryAfterSeconds, 'the recorded 429 fixture says Retry-After: 30');
  await drive(this);
});

When(/^the store answers HTTP 503$/, async function () {
  await drive(this);
});

When(/^fault injection delays responses beyond the host's fetch timeout$/, async function () {
  await drive(this);
});

// ---------------------------------------------------------------- settings

const settingOf = (s, key) => s.manifest.settings.find((x) => x.key === key);

When(/^quality is "([^"]+)" and a descriptor is requested$/, async function (quality) {
  const c = caseOf(this);
  const s = ms(this);
  assert.equal(c.settings.quality, quality);
  await signInAs(this, c.session);
  await callEntry(this, 'getDownload', c.args); // the default quality, for comparison
  s.high = assertResolved(this);
  s.mock.settings.setValues(c.settings);
  await callEntry(this, 'getDownload', c.args);
  s.chosen = assertResolved(this);
});

Then(/^the licence request asks for the standard rendition and the files are the standard ones$/, function () {
  const s = ms(this);
  const [high, standard] = licenceRequests(s);
  assert.equal(high.query.quality, 'high', 'the default is the high rendition');
  assert.equal(standard.query.quality, 'standard', 'the licence request asks for the standard rendition');
  const store = recordedLicence(s, TITLES.owned, s.session.access, 'standard');
  assert.deepEqual(s.chosen.files.map((f) => f.url), store.files.map((f) => `https://${STORE_HOST}${f.url}`));
  assert.deepEqual(s.chosen.files.map((f) => f.sizeBytes), store.files.map((f) => f.sizeBytes));
  s.chosen.files.forEach((f, i) => assert.ok(f.sizeBytes < s.high.files[i].sizeBytes, `standard file ${i} is smaller than the high one`));
});

When(/^the user has changed nothing$/, async function () {
  const c = caseOf(this);
  await callEntry(this, 'search', [{ text: '' }, null]);
  await signInAs(this, c.session);
  await callEntry(this, 'getDownload', c.args);
});

Then(/^the plugin uses marketplace "([^"]+)" and quality "([^"]+)", and its settings screen lists no Wi-Fi option$/, function (marketplace, quality) {
  const s = ms(this);
  assert.deepEqual(s.mock.settings.all(), { marketplace, quality });
  assert.deepEqual(settingOf(s, 'marketplace').options.map((o) => o.value), ['us', 'uk', 'de']);
  assert.deepEqual(settingOf(s, 'quality').options.map((o) => o.value), ['standard', 'high']);
  assert.deepEqual(s.manifest.settings.map((x) => x.key).sort(), ['marketplace', 'quality'], 'only the two declared settings');
  assert.doesNotMatch(JSON.stringify(s.manifest.settings), /wi-?fi|wireless|metered|cellular|mobile data/i, 'no Wi-Fi option');
  const search = requests(s).find((r) => isPath(r, WIRE.titles) && r.query.marketplace !== undefined);
  assert.equal(search.query.marketplace, marketplace, 'the search asked for the default marketplace');
  assert.equal(licenceRequests(s)[0].query.quality, quality, 'the licence request asked for the default quality');
});

When(/^the user opens the plugin's settings and taps Get with a credit$/, async function () {
  const c = caseOf(this);
  // The host shows its spend confirmation and only then calls acquire with the token it made. A plugin that is called
  // without one must never charge: no setting can switch the confirmation off.
  await acquireAs(this, c.title, 'credit');
});

Then(/^no credit-confirmation option is listed and the host shows its spend confirmation before acquire is called$/, function () {
  const s = ms(this);
  assert.doesNotMatch(
    JSON.stringify(s.manifest.settings.map((x) => [x.key, x.label])),
    /confirm|spend|purchase|credit|prompt|ask/i,
    'a setting touches spend confirmation',
  );
  assert.deepEqual(s.manifest.settings.map((x) => x.key).sort(), ['marketplace', 'quality']);
  for (const a of s.attempts) assertRejectedAttempt(a);
  assert.equal(purchaseRequests(s).length, 0, 'acquire without the host confirmation never reaches the purchase endpoint');
});

function assertRejectedAttempt(a) {
  assert.equal(a.result, undefined, 'a charge without a confirmation');
  assert.equal(a.error?.code, 'not-entitled');
}

When(/^a screen reader user opens the plugin's settings$/, function () {
  assert.ok(CASES['Settings screen is accessible']);
});

Then(/^each setting row has a label and current value, controls are at least 44 pt, and the screen scales to 200% text$/, function () {
  // What the plugin controls: a label and a valid current value for every row, and a label for every enum option.
  // The 44 pt controls and the 200% text scaling are properties of the app's settings screen (add-plugin-runtime
  // 6.5, whose widget tests REF-516 wires in); a manifest cannot affect them.
  const s = ms(this);
  const current = s.mock.settings.all();
  assert.ok(s.manifest.settings.length > 0, 'the plugin declares settings');
  for (const setting of s.manifest.settings) {
    assert.ok(typeof setting.label === 'string' && setting.label.trim().length > 0, `${setting.key} has a label`);
    assert.notEqual(current[setting.key], undefined, `${setting.key} has a current value`);
    if (setting.type === 'enum') {
      assert.ok(setting.options.every((o) => typeof o.label === 'string' && o.label.trim().length > 0), `${setting.key} options have labels`);
      assert.ok(setting.options.some((o) => o.value === current[setting.key]), `${setting.key} shows a value that is one of its options`);
    }
  }
});
