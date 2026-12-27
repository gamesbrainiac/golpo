import { Given, When, Then } from '@cucumber/cucumber';
import { existsSync, mkdirSync, readFileSync, readdirSync, statSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import assert from 'node:assert/strict';
import {
  GOOD_ENTRIES,
  OFFLINE_ENV,
  bundlePath,
  createProject,
  defaultEntries,
  editManifest,
  output,
  readManifest,
  requireCli,
  runCli,
  runHarness,
  runTool,
  sdk,
  sdkDir,
  sdkImportName,
  sha256File,
  tamperPackage,
  writeSource,
} from '../support/sdk.js';

// Steps of the @plugin-sdk scenarios (task REF-101). They shell out to the `golpo-plugin` CLI
// of packages/plugin_sdk through ../support/sdk.js. File setup and output assertions are real;
// a step that needs the CLI fails with "golpo-plugin CLI not built yet" until REF-102 onward
// provide it. Deferred scenarios never reach these steps (tools/bdd/tooling-skip.js).

/** A step whose behaviour only the named task can define. */
const pending = (task, what) => {
  throw new Error(`pending (${task}): ${what}`);
};

const setPath = (obj, path, value) => {
  const keys = path.split('.');
  const last = keys.pop();
  const parent = keys.reduce((o, k) => (o[k] ??= {}), obj);
  if (value === undefined) delete parent[last];
  else parent[last] = value === 'true' ? true : value === 'false' ? false : value;
};

const listing = (dir) => readdirSync(dir).filter((n) => n !== '.git').sort();

function walk(dir) {
  return readdirSync(dir).flatMap((n) => {
    const p = join(dir, n);
    return statSync(p).isDirectory() ? walk(p) : [p];
  });
}

// ---- project and source setup -------------------------------------------------------------

Given('an empty working directory', function () {
  sdk(this);
});

Given('a non-empty directory {string} exists', function (dir) {
  sdk(this);
  this.writeFile(`${dir}/keep.txt`, 'existing content\n');
  this.sdk.snapshot = { dir, files: listing(join(this.repoDir, dir)) };
});

Given('a plugin project declaring the capabilities {string}', function (caps) {
  createProject(this, caps.split(',').map((c) => c.trim()));
});

Given('the manifest sets {string} to {string}', function (path, value) {
  editManifest(this, (m) => setPath(m, path, value));
});

Given('the manifest is missing {string}', function (path) {
  editManifest(this, (m) => setPath(m, path, undefined));
});

Given('the manifest allows the network permission {string}', function (permission) {
  editManifest(this, (m) => m.permissions.network.push(permission));
});

// The manifest of the project (made here when the scenario has none yet) for one API version and one network permission.
function forApiAndNetwork(api, permission) {
  editManifest(this, (m) => {
    m.apiVersion = api;
    m.permissions.network = [permission];
  });
}

Given('a plugin project for API {string} with the network permission {string}', function (api, permission) {
  createProject(this, ['search']);
  this.sdk.entries = { ...CONFORMING_ENTRIES.search };
  writeSource(this);
  forApiAndNetwork.call(this, api, permission);
});

Given('the project is for API {string} with the network permission {string}', forApiAndNetwork);

Given('the manifest allows only the domain {string}', function (domain) {
  editManifest(this, (m) => {
    m.permissions.network = [domain];
  });
});

Given('the source implements {string} with a valid result', function (entry) {
  assert.ok(GOOD_ENTRIES[entry], `no valid sample implementation for ${entry}`);
  sdk(this).entries[entry] = GOOD_ENTRIES[entry];
  writeSource(this);
});

Given('the source implements {string} returning an item without {string}', function (entry, property) {
  assert.equal(entry, 'search', 'only search items are modelled');
  const item = { id: 'b1', title: 'A Book', authors: ['An Author'], availability: 'free' };
  delete item[property];
  sdk(this).entries.search = `async (query, page) => ({ items: [${JSON.stringify(item)}], nextPage: null })`;
  writeSource(this);
});

Given('the source calls {string}', function (expression) {
  sdk(this).preamble += `\nasync function unused() {\n  await ${expression};\n}\nvoid unused;\n`;
  writeSource(this);
});

Given('the source implements {string} so that its third parameter is exactly typed as {string}', function (entry, type) {
  const s = sdk(this);
  s.preamble +=
    `\ntype Equal<A, B> = (<T>() => T extends A ? 1 : 2) extends (<T>() => T extends B ? 1 : 2) ? true : false;\n`;
  s.entries[entry] =
    `async (id, method, options) => {\n    const exact: Equal<typeof options, ${type}> = true;\n    void exact;\n    throw new Error('unused');\n  }`;
  writeSource(this);
});

// API 1.0 is the only minor, so the SDK ships no later member. The scenario adds a clearly marked TEST ONLY pretend
// minor to the project the way the SDK itself will add a real one (module augmentation of the version registry in
// types/host.d.ts and types/entry-points.d.ts), and uses its member.
Given('the source uses a member introduced after API minor {string}', function (minor) {
  assert.equal(minor, '1.0', 'only a member after 1.0 can be modelled');
  const s = sdk(this);
  this.writeFile(
    'src/pretend-minor.d.ts',
    [
      '// TEST ONLY: a pretend API 1.1 with one host member.',
      `import '${sdkImportName()}';`,
      `declare module '${sdkImportName()}/host' {`,
      "  interface ApiMinorsUpTo { readonly '1.1': '1.0' | '1.1' }",
      "  interface HostMembersSince { readonly '1.1': { readonly pretendClipboard: { read(): Promise<string> } } }",
      '}',
      '',
    ].join('\n'),
  );
  s.preamble += '\nasync function unused() {\n  await host.pretendClipboard.read();\n}\nvoid unused;\n';
  writeSource(this);
});

Given('the source imports {string}', function (specifier) {
  sdk(this).preamble += `\nimport * as imported from '${specifier}';\nvoid imported;\n`;
  writeSource(this);
});

Given('the source embeds more than {int} MB of text', function (megabytes) {
  const s = sdk(this);
  s.preamble += `\nconst padding = '${'x'.repeat(megabytes * 1024 * 1024 + 1024)}';\n`;
  s.entries.search = `async (query, page) => ({ items: [{ id: padding, title: 'A Book' }], nextPage: null })`;
  writeSource(this);
});

Given('a test plugin whose {string} runs:', function (entry, body) {
  const s = sdk(this);
  if (!existsSync(join(this.repoDir, 'manifest.json'))) createProject(this, ['search']);
  s.entries = {
    ...defaultEntries(readManifest(this).capabilities),
    [entry]: `async (query, page) => {\n${body}\n    return { items: [], nextPage: null };\n  }`,
  };
  writeSource(this);
});

// What the conformance suite accepts for each capability the scenarios declare: results that pass the app's
// validators, stable ids, and a details answer for the id it was asked for.
const CONFORMING_ENTRIES = {
  search: {
    search: `async (query, page) => ({ items: [{ id: 'b1', title: 'A Book', authors: ['An Author'], availability: 'free' }] })`,
    getDetails: `async (id) => ({ id, title: 'A Book', authors: ['An Author'], availability: 'free' })`,
  },
  metadata: { lookupMetadata: `async (query) => []` },
};

Given('a test plugin declaring {string} that returns valid pages with stable ids', function (caps) {
  const declared = caps.split(',').map((c) => c.trim());
  createProject(this, declared);
  this.sdk.entries = Object.assign({}, ...declared.map((c) => CONFORMING_ENTRIES[c] ?? {}));
  writeSource(this);
});

Given('a plugin project declaring only the capability {string}', function (cap) {
  createProject(this, [cap]);
  this.sdk.entries = { ...(CONFORMING_ENTRIES[cap] ?? {}) };
  writeSource(this);
});

// Offline = the proxy and npm offline settings plus a guard preloaded into every node process the CLI starts
// (support/no-network.cjs): it refuses TCP, DNS, HTTP and fetch use and logs each attempt for the check below.
Given('the machine has no network access', function () {
  const s = sdk(this);
  const log = join(this.repoDir, '.no-network.log');
  writeFileSync(log, '');
  s.networkLog = log;
  const guard = join(dirname(fileURLToPath(import.meta.url)), '../support/no-network.cjs');
  Object.assign(s.env, OFFLINE_ENV, { GOLPO_NO_NETWORK_LOG: log, NODE_OPTIONS: `--require ${guard}` });
});

Given('a generated signing key {string}', function (file) {
  runCli(this, `golpo-plugin keygen --out ${file}`);
  this.assertExitCode(0);
});

Given('no signing key is provided by file or environment', function () {
  sdk(this).env.GOLPO_PLUGIN_KEY = '';
});

Given('an unsigned package {string}', function (file) {
  runCli(this, 'golpo-plugin build');
  this.assertExitCode(0);
  runCli(this, `golpo-plugin pack --out ${file}`);
  this.assertExitCode(0);
});

Given('a signed package {string}', function (file) {
  runCli(this, 'golpo-plugin keygen --out dev.key');
  this.assertExitCode(0);
  runCli(this, 'golpo-plugin build');
  this.assertExitCode(0);
  runCli(this, `golpo-plugin pack --out ${file}`);
  this.assertExitCode(0);
  runCli(this, `golpo-plugin sign ${file} --key dev.key`);
  this.assertExitCode(0);
});

Given('a recorded fixture for {string} answering {int} with the body {string}', function (request, status, body) {
  sdk(this);
  const [method, url] = request.split(' ');
  this.writeFile(
    'fixtures/recorded.json',
    JSON.stringify({ format: 1, fixtures: [{ request: { method, url }, response: { status, headers: {}, body } }] }, null, 2) + '\n',
  );
});

// The secret values the scenario "Recording redacts secrets" checks for; the endpoint is a loopback server the
// harness runner starts (harness-call.mjs), reached through the SDK's real Node transport.
const LIVE_SECRETS = { 'session-cookie-value': 'session-cookie-value', 'secret-access-token': 'secret-access-token' };

Given('a live endpoint answering with a {string} header and an {string} field', function (header, field) {
  sdk(this).live = {
    headers: { [header]: `session=${LIVE_SECRETS['session-cookie-value']}; HttpOnly` },
    json: { [field]: LIVE_SECRETS['secret-access-token'], user: 'bob' },
  };
});

Given('a vector in the shared set that the SDK validator disagrees with', function () {
  const s = sdk(this);
  const dir = join(this.repoDir, 'vectors');
  mkdirSync(dir, { recursive: true });
  writeFileSync(
    join(dir, 'manifest-disagreement.json'),
    JSON.stringify([{ name: 'disagreeing-vector', input: { id: 'My Plugin' }, expectedErrors: [] }], null, 2),
  );
  s.env.GOLPO_PLUGIN_VECTORS = dir;
});

Given('the SDK targets host API minor {string}', async function (minor) {
  requireCli();
  const { HOST_API, formatApiVersion } = await import(pathToFileURL(join(sdkDir, 'dist/manifest/versions.js')).href);
  assert.equal(formatApiVersion(HOST_API), minor, 'the SDK states a different target host API minor');
});

// ---- actions ------------------------------------------------------------------------------

When('the author runs {string}', function (command) {
  runCli(this, command);
});

When('the author successfully runs {string}', function (command) {
  runCli(this, command);
  this.assertExitCode(0);
});

When('the author builds the plugin twice', function () {
  const bundles = [];
  for (let i = 0; i < 2; i += 1) {
    runCli(this, 'golpo-plugin build');
    this.assertExitCode(0);
    bundles.push({ bytes: readFileSync(bundlePath(this)), hash: readManifest(this).bundle.sha256 });
  }
  this.sdk.bundles = bundles;
});

When('the author type-checks the project', function () {
  const tsc = join(sdkDir, 'node_modules/.bin/tsc');
  if (!existsSync(tsc)) throw new Error(`golpo-plugin CLI not built yet: ${tsc} does not exist (npm ci in packages/plugin_sdk)`);
  runTool(this, tsc, ['--noEmit', '-p', '.']);
});

When('the harness calls {string}', function (entry) {
  runHarness(this, entry);
});

When('the author records fixtures with the record option of MockHost in their own script', function () {
  // There is no `golpo-plugin test` flag for this: record mode is the `record` option of MockHost, so the step runs
  // the harness with record mode on (harness-call.mjs, the same SDK API an author's own script uses).
  assert.ok(this.sdk.live, 'no live endpoint was set up');
  runHarness(this, 'search', undefined, { record: { live: this.sdk.live } });
  this.assertExitCode(0);
});

When('one byte of the bundle in {string} is changed', function (file) {
  tamperPackage(this, file);
});

When('the shared vector tests run in the SDK', function () {
  requireCli();
  runTool(this, 'npx', ['vitest', 'run', 'test/validate.test.ts'], { cwd: sdkDir });
});

When('the SDK package contents are listed', function () {
  requireCli();
  runTool(this, 'npm', ['pack', '--dry-run', '--json'], { cwd: sdkDir });
  this.assertExitCode(0);
});

// ---- outcomes -----------------------------------------------------------------------------

Then('the command succeeds', function () {
  this.assertExitCode(0);
});

Then('the command fails', function () {
  this.assertFailed();
});

Then('the type check succeeds', function () {
  this.assertExitCode(0);
});

Then('the type check fails', function () {
  this.assertFailed();
});

Then('all commands succeeded', function () {
  const { results } = sdk(this);
  assert.ok(results.length > 0, 'no command was run');
  for (const r of results) assert.equal(r.code, 0, `${r.command} exited ${r.code}\n${r.stdout}${r.stderr}`);
});

Then('the output names {string}', function (text) {
  this.assertOutputContains(text);
});

Then('the output names {string} and {string}', function (a, b) {
  this.assertOutputContains(a);
  this.assertOutputContains(b);
});

Then('the output lists {string} and {string} together', function (a, b) {
  this.assertFailed();
  for (const code of [a, b]) this.assertOutputContains(code);
});

// Parity with the app: the shared vectors (tools/plugin-fixtures/vectors/manifest.json) are run by the app's Dart
// validator (golpo_core vectors_test.dart) and by the SDK's own tests, so a vector's expected codes ARE what the app
// reports. The output must carry exactly those manifest.* codes, read from the file rather than listed here.
Then('the output lists exactly the error codes the app reports for the shared vector {string}', function (name) {
  const file = join(dirname(fileURLToPath(import.meta.url)), '..', '..', 'plugin-fixtures', 'vectors', 'manifest.json');
  const found = JSON.parse(readFileSync(file, 'utf8')).cases.find((c) => c.name === name);
  assert.ok(found, `no shared vector named ${name}`);
  const expected = [...new Set(found.expected.errors.map((e) => e.code))].sort();
  assert.ok(expected.length >= 2, `vector ${name} must expect at least two distinct codes`);
  const listed = [...new Set((output(this).match(/manifest\.[a-z]+(?:-[a-z]+)+/g) ?? []))].sort();
  assert.deepEqual(listed, expected, `output codes differ from the app's for vector ${name}\n${output(this)}`);
});

Then('the output reports the bundle size and the limit {string}', function (limit) {
  this.assertOutputContains(limit);
  assert.match(output(this), /\d[\d.,]*\s*(MB|MiB|KB|bytes)/i, 'expected the bundle size in the output');
});

Then('the output reports the package as unsigned', function () {
  assert.match(output(this), /unsigned/i);
});

Then('the output shows the public key and the key id', function () {
  assert.match(output(this), /public/i);
  assert.match(output(this), /key ?id/i);
});

Then('the output shows the key id and the bundle hash', function () {
  assert.match(output(this), /key ?id/i);
  this.assertOutputContains(readManifest(this).bundle.sha256);
});

Then('the output contains no private key material', function () {
  const key = readFileSync(join(this.repoDir, 'dev.key'), 'utf8');
  const fragments = key.split(/[^A-Za-z0-9+/=_-]+/).filter((f) => f.length >= 16);
  assert.ok(fragments.length > 0, 'the key file holds no recognisable key material');
  for (const f of fragments) assert.ok(!output(this).includes(f), 'private key material found in the output');
});

Then('the output warns that types for API version {string} are unavailable', function (version) {
  assert.match(output(this), /warn/i);
  this.assertOutputContains(version);
  assert.match(output(this), /unavailable/i);
});

Then('the output names the directory {string}', function (dir) {
  this.assertOutputContains(dir);
});

Then('the directory {string} is unchanged', function (dir) {
  assert.deepEqual(listing(join(this.repoDir, dir)), this.sdk.snapshot.files);
});

Then('no project directory was created', function () {
  assert.deepEqual(listing(this.repoDir), []);
});

Then('the project builds and its tests pass offline', function () {
  const project = join(this.repoDir, 'org.example.books');
  this.sdk.env = { ...this.sdk.env, ...OFFLINE_ENV };
  // The project names the SDK as a dependency (it holds no path of this machine), and the SDK is not published: install it
  // from a package file built here, as the getting-started tutorial does.
  runTool(this, 'npm', ['pack', '--ignore-scripts', '--silent', '--pack-destination', this.repoDir], { cwd: sdkDir });
  this.assertExitCode(0);
  const tarball = this.result.stdout.trim().split('\n').pop();
  runTool(this, 'npm', ['install', '--save-dev', join(this.repoDir, tarball)], { cwd: project });
  this.assertExitCode(0);
  for (const args of [['run', 'build'], ['test']]) {
    runTool(this, 'npm', args, { cwd: project });
    this.assertExitCode(0);
  }
});

Then('both bundles are byte-identical and carry the same hash', function () {
  const [a, b] = this.sdk.bundles;
  assert.ok(a.bytes.equals(b.bytes), 'bundles differ');
  assert.ok(a.hash && a.hash === b.hash, 'bundle.sha256 differs or is empty');
  assert.equal(a.hash, sha256File(bundlePath(this)));
});

Then('the private key file {string} is readable only by its owner', function (file) {
  const mode = statSync(join(this.repoDir, file)).mode & 0o777;
  assert.equal(mode & 0o077, 0, `mode is ${mode.toString(8)}`);
});

Then('the output explains how to provide a key with {string} or {string}', function (flag, variable) {
  this.assertFailed();
  this.assertOutputContains(flag);
  this.assertOutputContains(variable);
});

Then('the harness aborts the call with {string} reason {string}', function (kind, reason) {
  this.assertFailed();
  this.assertOutputContains(kind);
  this.assertOutputContains(reason);
});

Then('the call rejects with {string} reason {string}', function (kind, reason) {
  // The host refused the request and the plugin's promise rejected with that host.PluginError (harness-call.mjs).
  this.assertFailed();
  this.assertOutputContains(`rejected with ${kind} reason ${reason}`);
});

Then('the plugin receives status {int} and body {string}', function (status, body) {
  this.assertExitCode(0);
  this.assertOutputContains(`status=${status}`);
  this.assertOutputContains(body);
});

Then('the test fails naming the request {string}', function (request) {
  this.assertFailed();
  this.assertOutputContains(request);
});

Then('no network connection was attempted', function () {
  assert.doesNotMatch(output(this), /ENOTFOUND|ECONNREFUSED|ETIMEDOUT|ENETUNREACH|127\.0\.0\.1:9/);
  const log = sdk(this).networkLog;
  if (log !== undefined) assert.equal(readFileSync(log, 'utf8'), '', 'a network attempt was made');
});

Then('the harness rejects the result naming the accessor property {string}', function (property) {
  this.assertFailed();
  this.assertOutputContains(property);
  assert.match(output(this), /accessor|getter/i);
});

Then('the saved fixture contains redaction markers instead of {string} and {string}', function (a, b) {
  const files = walk(join(this.repoDir, 'fixtures'));
  assert.ok(files.length > 0, 'no fixture was saved');
  const text = files.map((f) => readFileSync(f, 'utf8')).join('\n');
  assert.match(text, /redact/i);
  assert.ok(!text.includes(a) && !text.includes(b), 'a secret value was saved');
  assert.ok(!output(this).includes(a) && !output(this).includes(b), 'a secret value reached the output');
});

/** The checks of the suite's report: `{ status, id }` of every `PASS|FAIL|SKIP  <group>.<name>` line. */
const suiteChecks = (world) =>
  [...output(world).matchAll(/^ {2}(PASS|FAIL|SKIP) {2}([a-z-]+\.[a-z-]+)\b/gm)].map((m) => ({ status: m[1], id: m[2] }));

Then('the suite reports all {string} checks as passed', function (capability) {
  this.assertExitCode(0);
  const checks = suiteChecks(this).filter((c) => c.id.startsWith(`${capability}.`));
  assert.ok(checks.length > 0, `the report has no ${capability} checks:\n${output(this)}`);
  const unpassed = checks.filter((c) => c.status !== 'PASS');
  assert.deepEqual(unpassed, [], `${capability} checks that did not pass:\n${output(this)}`);
});

Then('the suite fails the {string} check and explains that {string} must be used', function (check, rule) {
  this.assertFailed();
  const failed = suiteChecks(this).filter((c) => c.status === 'FAIL' && c.id.endsWith(`.${check}`));
  assert.ok(failed.length > 0, `no ${check} check failed:\n${output(this)}`);
  this.assertOutputContains(rule);
});

Then('no search, source or account checks are run', function () {
  const checks = suiteChecks(this);
  assert.ok(checks.length > 0, `the report has no checks:\n${output(this)}`);
  assert.deepEqual(
    checks.filter((c) => /^(search|source|account)\./.test(c.id)),
    [],
  );
  assert.ok(checks.some((c) => c.id.startsWith('metadata.')), 'the metadata checks were not run');
});

Then('the documentation defined by plugin-author-docs is present', function () {
  const files = JSON.parse(this.result.stdout)[0].files.map((f) => f.path);
  const required = [
    'docs-dist/index.html',
    'docs-dist/guides/getting-started.html',
    ...['search', 'source', 'account', 'metadata', 'progress-sync', 'texts'].map((c) => `docs-dist/guides/${c}.html`),
    'docs-dist/guides/combined.html',
    ...['manifest', 'host-api', 'entry-points', 'errors', 'limits'].map((r) => `docs-dist/reference/${r}.html`),
  ];
  const missing = required.filter((f) => !files.includes(f));
  assert.deepEqual(missing, [], `documentation missing from the package: ${missing.join(', ')}`);
});

Then('the run fails naming the vector {string}', function (name) {
  this.assertFailed();
  this.assertOutputContains(name);
});

// ---- request log in the test harness (NRL-301) ----------------------------------------------
// Each scenario writes a small plugin whose search fetches addresses, runs the real `golpo-plugin test` (which builds
// first) and reads its real output.

const SECRET_TOKEN = 'TEST-TOKEN-8c41d2e7';

/** A search plugin that makes `urls` requests in order, with `fixtures` as its recorded answers. */
function requestingPlugin(world, urls, fixtures) {
  createProject(world, ['search']);
  const s = sdk(world);
  s.entries = {
    ...defaultEntries(['search']),
    search: `async (query, page) => {\n${urls.map((u) => `    await host.fetch(${JSON.stringify(u)});`).join('\n')}\n    return { items: [], nextPage: null };\n  }`,
  };
  writeSource(world);
  world.writeFile(
    'fixtures/recorded.json',
    JSON.stringify(
      {
        format: 1,
        fixtures: fixtures.map((url) => ({ request: { method: 'GET', url }, response: { status: 200, headers: {}, body: { json: {} } } })),
      },
      null,
      2,
    ) + '\n',
  );
}

Given('a plugin test that fetches an address without a fixture', function () {
  requestingPlugin(this, ['https://example.org/known', 'https://example.org/api?q=dogs'], ['https://example.org/known', 'https://example.org/api?q=cats']);
});

Given('a plugin test that fetches a host that is missing from permissions.network', function () {
  requestingPlugin(this, ['https://not-listed.example.net/v1/x'], []);
});

Given('a plugin test that fetches an address with a token parameter', function () {
  requestingPlugin(this, [`https://example.org/api?q=dogs&token=${SECRET_TOKEN}`], ['https://example.org/api?q=cats']);
});

When('the plugin test fails', function () {
  runCli(this, 'golpo-plugin test');
  assert.equal(this.result.code, 1, `expected the test to fail (exit 1), got ${this.result.code}\n${output(this)}`);
});

Then('the output lists the requests of that test in order', function () {
  const out = output(this);
  assert.match(out, /requests in this check \(\d+\)/);
  const known = out.indexOf('GET https://example.org/known, status 200');
  const missing = out.indexOf('GET https://example.org/api?q=dogs, nothing was sent');
  assert.ok(known >= 0, `the answered request is not listed:\n${out}`);
  assert.ok(missing > known, `the unanswered request does not follow it:\n${out}`);
});

Then('the output names the address that had no fixture', function () {
  const out = output(this);
  assert.match(out, /no fixture answers GET https:\/\/example\.org\/api\?q=dogs/);
  assert.match(out, /\[refused: no-fixture\]/);
  assert.match(out, /the nearest is GET https:\/\/example\.org\/api\?q=cats/);
});

Then('the output names the host and says it is missing from permissions.network', function () {
  const out = output(this);
  assert.match(out, /GET https:\/\/not-listed\.example\.net\/v1\/x, nothing was sent \[refused: host-not-in-manifest\]/);
  assert.match(out, /not-listed\.example\.net is missing from permissions\.network/);
});

Then('the output shows the parameter as redacted', function () {
  const out = output(this);
  assert.match(out, /requests in this check/);
  assert.match(out, /token=\[REDACTED\]/);
  assert.ok(!out.includes(SECRET_TOKEN), `the token value is in the output:\n${out}`);
});
