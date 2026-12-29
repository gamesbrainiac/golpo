// `make e2e-android` against a pretend adb: every refusal, every way a run can end, and the one rule that
// matters most, checked over the calls of ALL runs in this file: nothing but a version query ever names the
// listener's own Golpo. No device, no build.
import assert from 'node:assert/strict';
import { execFileSync, spawn, spawnSync } from 'node:child_process';
import { chmodSync, existsSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { createServer } from 'node:https';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { after, before, test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { isAllowed, LISTENER_IDS, TEST_ID } from '../adb.mjs';
import { collectFixtures, repoRoot } from '../fixtures.mjs';
import { JOURNEYS } from '../journeys.mjs';
import { FAULTS } from '../store-faults.mjs';
import { draculaShortened, HEADINGS } from '../../../packages/golpo_core/test/fixtures/companion/make-dracula-shortened.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const root = mkdtempSync(join(tmpdir(), 'golpo-e2e-test-'));
after(() => rmSync(root, { recursive: true, force: true }));

const sdk = join(root, 'sdk');
mkdirSync(join(sdk, 'platform-tools'), { recursive: true });
mkdirSync(join(sdk, 'build-tools/36.0.0'), { recursive: true });
const program = (path, text) => (writeFileSync(path, text), chmodSync(path, 0o755));
program(join(sdk, 'platform-tools/adb'), `#!/bin/sh\nexec "${process.execPath}" "${join(here, 'fake-adb.mjs')}" "$@"\n`);
// The pretend APK is a text file holding its application id.
program(join(sdk, 'build-tools/36.0.0/aapt2'), `#!/bin/sh\nfor f; do :; done\nif grep -q unreadable "$f"; then exit 1; fi\necho "package: name='$(cat "$f")' versionCode='1'"\n`);
program(join(root, 'build.sh'), '#!/bin/sh\necho "pretend build ${MODE:-unset}"\necho "made: $E2E_MADE_FIXTURES"\necho "store build: ${E2E_MOCK_STORE:-no}"\nexit "${FAKE_BUILD_STATUS:-0}"\n');

// Pretend scripts of the mock store and its DNS responder: they record their calls beside those of adb.
for (const service of ['store', 'dns']) {
  program(
    join(root, `${service}.sh`),
    `echo "[\\"${service}\\",\\"$1\\"]" >> "$FAKE_STATE/calls"
log="$MOCK_STORE_RUN_DIR/mock-store-${service === 'store' ? 'node' : 'dns'}.log"
[ "$1" = start ] && echo "log of the ${service}, token \${MOCK_STORE_CONTROL_TOKEN:-new}, network \${MOCK_STORE_ALLOW_NETWORK:-no}" > "$log"
[ "$1" = start ] && [ -n "$FAKE_PEER" ] && echo "2026-12-29T00:00:00.000Z refused peer $FAKE_PEER" >> "$log"
case " $FAKE_SERVICES " in
  *" ${service}-$1-fails "*) echo "${service}: not healthy; the log of the ${service} follows" >&2; exit 1 ;;
  *" ${service}-$1-hangs "*) : > "$FAKE_STATE/hanging"; sleep 60 ;;
  *" ${service}-$1-runs "*) echo "${service}: already running as process 7" >&2; exit 1 ;;
esac
`,
  );
}

// The admin interface of the pretend store: over the store's own kind of TLS, it records what it is told. `adminRefuses`:
// the start of the requests ("POST /admin/faults") that it answers with 500.
const pki = join(root, 'pki');
const admin = { requests: [], refuses: null };
let adminServer;
before(async () => {
  execFileSync('sh', [join(repoRoot, 'tools/mock-store/pki/gen.sh'), '--out', pki]);
  adminServer = createServer({ key: readFileSync(join(pki, 'server.key')), cert: readFileSync(join(pki, 'server.pem')) }, (req, res) => {
    let body = '';
    req.on('data', (d) => (body += d));
    req.on('end', () => {
      const what = `${req.method} ${req.url}`;
      admin.requests.push({ what, body, token: req.headers['x-control-token'] });
      res.statusCode = admin.refuses && what.startsWith(admin.refuses) ? 500 : what === 'POST /admin/faults' ? 201 : 200;
      res.end('{}');
    });
  });
  await new Promise((resolve) => adminServer.listen(0, '127.0.0.1', resolve));
});
after(() => adminServer.close());

program(join(root, 'say'), '#!/bin/sh\nwhile [ $# -gt 0 ]; do [ "$1" = -o ] && printf RIFF > "$2"; shift; done\n');

/** Every call of every run: [{ name, calls }]. */
const everyRun = [];
let runs = 0;

async function e2e(name, { apkId = TEST_ID, fake = {}, env = {}, args = [], left = false, interruptAt = null } = {}) {
  const state = join(root, `run-${++runs}`);
  const out = join(state, 'out');
  mkdirSync(state);
  admin.requests = [];
  writeFileSync(join(state, 'calls'), '');
  writeFileSync(join(state, 'app.apk'), apkId);
  if (left) writeFileSync(join(state, 'installed'), '');
  const base = { ...process.env };
  for (const key of ['CI', 'DEVICE', 'ONLY', 'KEEP', 'MODE', 'SPEECH_DATA', 'TARGET', 'ANDROID_SERIAL', 'ANDROID_SDK_ROOT']) delete base[key];
  const child = spawn(process.execPath, [join(here, '../run.mjs'), ...args], {
    env: {
      ...base,
      ANDROID_HOME: sdk,
      E2E_BUILD: join(root, 'build.sh'),
      E2E_SAY: join(root, 'say'),
      E2E_APK: join(state, 'app.apk'),
      E2E_OUT: out,
      E2E_POLL_MS: '5',
      E2E_STORE: join(root, 'store.sh'),
      E2E_DNS: join(root, 'dns.sh'),
      E2E_STORE_PORT: String(adminServer.address().port),
      E2E_STORE_CA: join(pki, 'ca.pem'),
      MOCK_STORE_RUN_DIR: state,
      ONLY: 'playback,estimate',
      FAKE_STATE: state,
      FAKE: JSON.stringify(fake),
      ...env,
    },
  });
  let output = '';
  child.stdout.on('data', (d) => (output += d));
  child.stderr.on('data', (d) => (output += d));
  const closed = new Promise((resolve) => child.on('close', resolve));
  if (interruptAt) {
    while (!existsSync(join(state, interruptAt))) await new Promise((r) => setTimeout(r, 10));
    child.kill('SIGINT');
    // An impatient listener: the second one must not stop the clean-up.
    setTimeout(() => child.kill('SIGINT'), 30);
  }
  const status = await closed;
  const calls = readFileSync(join(state, 'calls'), 'utf8').split('\n').filter(Boolean).map((l) => JSON.parse(l));
  everyRun.push({ name, calls });
  assert.ok(!output.includes('SERIAL'), `a serial number was printed:\n${output}`);
  for (const { token } of admin.requests) assert.ok(token?.length === 64 && !output.includes(token), `the control token was printed:\n${output}`);
  const has = (verb) => calls.some((c) => c.includes(verb));
  return { status, output, calls, has, out, installed: existsSync(join(state, 'installed')), files: existsSync(out) ? readdirSync(out).sort() : [] };
}

test('a good run: one PASS line per journey, logs and pictures, the test copy removed', async () => {
  const r = await e2e('good');
  assert.equal(r.status, 0, r.output);
  assert.match(r.output, /^PASS playback \(\d+ s\)$/m);
  assert.match(r.output, /^PASS estimate \(\d+ s\)$/m);
  assert.match(r.output, /after: me\.nafiulis\.golpo: unchanged/);
  assert.equal(r.installed, false);
  assert.deepEqual(r.files, ['estimate-end.png', 'estimate.device.log', 'estimate.log', 'golpo-test.apk', 'playback-end.png', 'playback.device.log', 'playback.log']);
  // Permission for the test copy only, after the install and before the first journey.
  const line = r.calls.map((c) => c.slice(2).join(' '));
  assert.ok(line.indexOf(`shell pm grant ${TEST_ID} android.permission.POST_NOTIFICATIONS`) > line.findIndex((l) => l.startsWith('install ')));
  // The listener's versions are read before anything is installed and again at the very end.
  assert.ok(line.indexOf('shell dumpsys package me.nafiulis.golpo') < line.findIndex((l) => l.startsWith('install ')));
  assert.equal(line.at(-2), 'shell dumpsys package me.nafiulis.golpo');
  assert.equal(line.at(-1), 'shell dumpsys package me.nafiulis.golpo.open');
});

test('MODE=profile: the build is told, only the journeys made for it run, the test copy is removed', async () => {
  const r = await e2e('profile', { env: { MODE: 'profile', ONLY: '' } });
  assert.equal(r.status, 0, r.output);
  assert.match(r.output, /pretend build profile/);
  assert.deepEqual([...r.output.matchAll(/^PASS (\S+)/gm)].map((m) => m[1]), JOURNEYS.filter((j) => j.profile).map((j) => j.name));
  assert.match(r.output, /after: me\.nafiulis\.golpo: unchanged/);
  assert.equal(r.installed, false);
  assert.match((await e2e('debug by default', { env: { MODE: '' } })).output, /pretend build debug/);
});

test('before Android 13 there is no notification permission to give', async () => {
  const r = await e2e('old Android', { fake: { sdk: 31 } });
  assert.equal(r.status, 0, r.output);
  assert.ok(!r.calls.some((c) => c.join(' ').includes('pm grant')));
});

test('refused with nothing but the device list read', async (t) => {
  const two = 'SERIAL-ONE\tdevice\nSERIAL-TWO\tdevice\n';
  for (const [name, options, message] of [
    ['no device', { fake: { devices: '' } }, /no device attached/],
    ['two devices', { fake: { devices: two } }, /2 devices attached; name one with DEVICE/],
    ['unauthorised', { fake: { devices: 'SERIAL-ONE\tunauthorized\n' } }, /has not authorised this computer/],
    ['offline', { fake: { devices: 'SERIAL-ONE\toffline\n' } }, /not ready \(offline\)/],
    ['DEVICE not attached', { env: { DEVICE: 'SERIAL-NINE' } }, /named by DEVICE is not attached/],
    ['the store id in the APK', { apkId: 'me.nafiulis.golpo' }, /the built APK is me\.nafiulis\.golpo, not the test copy.*listener's own/],
    ['the open id in the APK', { apkId: 'me.nafiulis.golpo.open' }, /the built APK is me\.nafiulis\.golpo\.open, not the test copy.*listener's own/],
    ['an id that only starts like the test copy', { apkId: `${TEST_ID}.x` }, /not the test copy/],
    ['an unreadable APK', { apkId: 'unreadable' }, /could not be read/],
    ['a CI service', { env: { CI: 'true' } }, /never run on a CI service/],
    ['an unknown MODE', { env: { MODE: 'release' } }, /MODE is debug or profile, not release/],
    ['a debug journey with MODE=profile', { env: { MODE: 'profile' } }, /playback, estimate not made for MODE=profile/],
    ['the listener\'s id in a profile APK', { apkId: 'me.nafiulis.golpo', env: { MODE: 'profile', ONLY: 'plugin-isolation' } }, /not the test copy/],
    ['an unknown journey', { env: { ONLY: 'nope' } }, /no journey named nope/],
  ]) {
    await t.test(name, async () => {
      const r = await e2e(name, options);
      assert.equal(r.status, 2, r.output);
      assert.match(r.output, message);
      assert.deepEqual(r.calls.filter((c) => c[0] !== 'devices'), []);
    });
  }
});

test('a failed build touches nothing', async () => {
  const r = await e2e('build fails', { env: { FAKE_BUILD_STATUS: '3' } });
  assert.equal(r.status, 1);
  assert.deepEqual(r.calls, [['devices']]);
});

test('DEVICE picks one of two devices, and every later call names it', async () => {
  const r = await e2e('DEVICE', { env: { DEVICE: 'SERIAL-TWO' }, fake: { devices: 'SERIAL-ONE\tdevice\nSERIAL-TWO\tdevice\n' } });
  assert.equal(r.status, 0, r.output);
  assert.ok(r.calls.slice(1).every((c) => c[0] === '-s' && c[1] === 'SERIAL-TWO'));
});

test('an install that fails is reported, cleaned up after and not a pass', async () => {
  const r = await e2e('install fails', { fake: { installFails: true } });
  assert.equal(r.status, 1);
  assert.match(r.output, /could not be installed: .*on <device>.*INSTALL_FAILED_USER_RESTRICTED/s);
  assert.ok(r.has('uninstall'));
  assert.ok(!r.calls.some((c) => c.join(' ').includes('am start')));
  assert.match(r.output, /after: me\.nafiulis\.golpo: unchanged/);
});

test('a failing journey: a FAIL line, the others still run, the test copy is removed', async () => {
  const r = await e2e('journey fails', { fake: { results: { playback: 'fail' } } });
  assert.equal(r.status, 1);
  assert.match(r.output, /^FAIL playback \(\d+ s\): Some tests failed\.$/m);
  assert.match(r.output, /^PASS estimate/m);
  assert.match(r.output, /1 of 2 journeys failed/);
  assert.equal(r.installed, false);
});

test('a test copy that dies, and one that never ends, are failures', async () => {
  const died = await e2e('crash', { fake: { results: { playback: 'crash' } } });
  assert.match(died.output, /^FAIL playback .*stopped by itself/m);
  assert.match(died.output, /^PASS estimate/m);
  const hung = await e2e('never ends', { fake: { results: { estimate: 'hang' } }, env: { E2E_LIMIT_MS: '300' } });
  assert.match(hung.output, /^FAIL estimate .*no result/m);
  for (const r of [died, hung]) {
    assert.equal(r.status, 1);
    assert.equal(r.installed, false);
  }
});

for (const [name, fake] of [
  ['a journey', { results: { playback: 'hang' } }],
  ['the install', { installHangs: true }],
]) {
  test(`Ctrl-C during ${name}: the test copy is removed and the versions compared`, async () => {
    const r = await e2e(`interrupted in ${name}`, { fake, interruptAt: 'hanging' });
    assert.equal(r.status, 130, r.output);
    assert.match(r.output, /interrupted: cleaning up/);
    assert.match(r.output, new RegExp(`removed ${TEST_ID}`));
    assert.match(r.output, /after: me\.nafiulis\.golpo: unchanged/);
    assert.equal(r.installed, false);
  });
}

test("a listener's Golpo that changes during the run fails it loudly", async () => {
  const r = await e2e('store app changes', { fake: { changesDuringRun: true } });
  assert.equal(r.status, 1);
  assert.match(r.output, /THE INSTALLED me\.nafiulis\.golpo CHANGED DURING THE RUN.*2026-12-01 09:00:00.*2026-12-26 11:11:11/);
  assert.equal(r.installed, false);
});

test('KEEP=1 leaves the test copy, and the next run removes it before it installs', async () => {
  const kept = await e2e('KEEP=1', { env: { KEEP: '1' } });
  assert.equal(kept.status, 0, kept.output);
  assert.equal(kept.installed, true);
  assert.ok(!kept.has('uninstall'));
  const next = await e2e('after KEEP=1', { left: true });
  const verbs = next.calls.map((c) => c[2]);
  assert.ok(verbs.indexOf('uninstall') < verbs.indexOf('install'));
  assert.equal(next.installed, false);
});

test('--clean only removes the test copy', async () => {
  const r = await e2e('clean', { args: ['--clean'], left: true });
  assert.equal(r.status, 0, r.output);
  assert.equal(r.installed, false);
  assert.deepEqual([...new Set(r.calls.slice(1).map((c) => c.slice(2).join(' ')))], [
    ...['ro.boot.qemu', 'ro.kernel.qemu', 'ro.hardware'].map((p) => `shell getprop ${p}`),
    `shell dumpsys package ${TEST_ID}`,
    `uninstall ${TEST_ID}`,
  ]);
  assert.match((await e2e('clean with nothing', { args: ['--clean'] })).output, /nothing to remove/);
});

// ------------------------------------------------------------ the emulator

const EMULATOR = {
  devices: 'emulator-5554\tdevice\n',
  props: { 'ro.boot.qemu': '1' },
  settings: { private_dns_mode: 'off', captive_portal_mode: '0' },
  storeAddress: '10.0.2.2',
};
const onEmulator = (name, { fake = {}, env = {}, ...rest } = {}) =>
  e2e(name, { fake: { ...EMULATOR, ...fake }, env: { TARGET: 'emulator', ONLY: '', ...env }, ...rest });
const services = (r) => r.calls.filter((c) => ['store', 'dns'].includes(c[0])).map((c) => c.join(' '));
const STORE_JOURNEYS = JOURNEYS.filter((j) => j.emulator).map((j) => j.name);
const everyService = ['store start', 'dns start', 'store health', 'dns stop', 'store stop'];

test('TARGET=emulator: the store runs around its journeys, its log is kept, the test copy is removed', async () => {
  const r = await onEmulator('emulator');
  assert.equal(r.status, 0, r.output);
  assert.deepEqual([...r.output.matchAll(/^PASS (\S+)/gm)].map((m) => m[1]), STORE_JOURNEYS);
  assert.match(r.output, /store build: 1/);
  assert.deepEqual(services(r), everyService);
  assert.ok(r.files.includes('store-service.log') && r.files.includes('store-dns.log') && r.files.includes('golpo-test.apk'));
  assert.equal(r.installed, false);
  assert.match(r.output, /after: me\.nafiulis\.golpo\.open: unchanged/);
  assert.ok(r.calls.every((c) => ['devices', 'store', 'dns'].includes(c[0]) || (c[0] === '-s' && c[1] === 'emulator-5554')));
  assert.ok(!r.calls.some((c) => c.join(' ').includes('settings put')));
});

test('TARGET=emulator: every journey gets a new store and a new test copy, and leaves no fault, also after a failure', async () => {
  assert.deepEqual(STORE_JOURNEYS, ['mock-store', ...['expired-token', 'rate-limit', 'slow', 'corrupt-file', 'no-credits', 'refused'].map((n) => `mock-store-${n}`)]);
  const r = await onEmulator('fresh for each', { fake: { results: { 'mock-store-slow': 'fail', 'mock-store-rate-limit': 'crash' } } });
  assert.equal(r.status, 1, r.output);
  assert.deepEqual([...r.output.matchAll(/^(PASS|FAIL) (\S+)/gm)].map((m) => m[2]), STORE_JOURNEYS);
  assert.match(r.output, /2 of 7 journeys failed/);
  assert.deepEqual(admin.requests.map((q) => q.what), STORE_JOURNEYS.flatMap(() => ['POST /admin/reset', 'DELETE /admin/faults']));
  const steps = r.calls.map((c) => c.slice(2).join(' ')).filter((l) => /^(install|uninstall|shell (am start|pm grant))/.test(l)).map((l) => l.replace(/^shell /, '').split(' ')[0]);
  const once = ['install', 'pm', 'am', 'uninstall'];
  assert.deepEqual(steps, STORE_JOURNEYS.flatMap(() => once));
  for (const name of STORE_JOURNEYS) assert.ok(r.files.includes(`${name}.store.log`), name);
  assert.equal(r.installed, false);
});

test('a journey asks for a fault by name, and the store is told; the token is new for each run', async () => {
  const only = { ONLY: 'mock-store-corrupt-file' };
  const r = await onEmulator('faults', { env: only, fake: { asks: { 'mock-store-corrupt-file': ['corrupt-file', 'none', 'too-slow'] } } });
  assert.equal(r.status, 0, r.output);
  assert.deepEqual(admin.requests.map((q) => q.what), ['POST /admin/reset', 'POST /admin/faults', 'DELETE /admin/faults', 'POST /admin/faults', 'DELETE /admin/faults']);
  assert.deepEqual(admin.requests.filter((q) => q.body).map((q) => JSON.parse(q.body)), [FAULTS['corrupt-file'], FAULTS['too-slow']]);
  const [token] = new Set(admin.requests.map((q) => q.token));
  assert.ok(!r.calls.some((c) => c.join(' ').includes(token)), 'the device is never told the token');
  await onEmulator('faults again', { env: only });
  assert.notEqual(admin.requests[0].token, token);
});

test('a fault that cannot be switched fails its journey, which is told, and the faults are cleared', async (t) => {
  const only = { ONLY: 'mock-store-slow' };
  for (const [name, refuses, asks, message, told] of [
    ['the store refuses', 'POST /admin/faults', ['slow'], /the mock store did not take POST \/admin\/faults: status 500/, true],
    ['an unknown fault', null, ['burn-everything'], /no fault is named "burn-everything"/, true],
    ['the faults cannot be cleared', 'DELETE /admin/faults', [], /the mock store did not take DELETE \/admin\/faults: status 500/, false],
  ]) {
    await t.test(name, async () => {
      admin.refuses = refuses;
      const r = await onEmulator(name, { env: only, fake: { asks: { 'mock-store-slow': asks } } });
      admin.refuses = null;
      assert.equal(r.status, 1, r.output);
      assert.match(r.output, /^FAIL mock-store-slow /m);
      assert.match(r.output, message);
      assert.equal(r.calls.some((c) => c.join(' ').includes("echo 1 failed > files/e2e/fault-answer")), told);
      assert.equal(admin.requests.at(-1).what, 'DELETE /admin/faults');
      assert.equal(r.installed, false);
    });
  }
});

test('TARGET=emulator passes over a tablet that is plugged in as well', async () => {
  const r = await onEmulator('emulator beside a tablet', { fake: { devices: 'SERIAL-ONE\tdevice\nemulator-5554\tdevice\n' } });
  assert.equal(r.status, 0, r.output);
  assert.ok(!r.calls.some((c) => c[1] === 'SERIAL-ONE'));
});

test('nothing is installed on the wrong kind of device', async (t) => {
  for (const [name, options, message] of [
    ['a tablet with TARGET=emulator', { env: { TARGET: 'emulator', ONLY: '' } }, /no emulator is running/],
    ['a tablet named by DEVICE with TARGET=emulator', { env: { TARGET: 'emulator', ONLY: '', DEVICE: 'SERIAL-ONE' } }, /DEVICE is not an emulator/],
    ['a device that is only called like an emulator', { fake: { ...EMULATOR, props: {} }, env: { TARGET: 'emulator', ONLY: '' } }, /does not say that it is an emulator/],
    ['an emulator without TARGET', { fake: { devices: EMULATOR.devices } }, /this is an emulator/],
    ['an emulator under another name without TARGET', { fake: { props: { 'ro.kernel.qemu': '1' } } }, /this is an emulator/],
    ['newer emulator images without TARGET', { fake: { props: { 'ro.hardware': 'ranchu' } } }, /this is an emulator/],
    ['an unknown TARGET', { env: { TARGET: 'phone' } }, /TARGET is tablet or emulator, not phone/],
    ['MODE=profile on the emulator', { fake: EMULATOR, env: { TARGET: 'emulator', ONLY: '', MODE: 'profile' } }, /only a debug build can trust the mock store/],
    ['a journey of the tablet on the emulator', { fake: EMULATOR, env: { TARGET: 'emulator' } }, /playback, estimate not made for TARGET=emulator/],
    ['the mock-store journey on a tablet', { env: { ONLY: 'mock-store' } }, /mock-store is skipped here: .*TARGET=emulator/],
    ["the listener's id in the emulator's APK", { apkId: 'me.nafiulis.golpo.open', fake: EMULATOR, env: { TARGET: 'emulator', ONLY: '' } }, /not the test copy/],
  ]) {
    await t.test(name, async () => {
      const r = await e2e(name, options);
      assert.equal(r.status, 2, r.output);
      assert.match(r.output, message);
      for (const verb of ['install', 'uninstall']) assert.ok(!r.has(verb), verb);
      assert.ok(!r.calls.some((c) => c.join(' ').includes('am start')));
    });
  }
});

test('an emulator that would not find the store is refused before the build, with what to do', async (t) => {
  for (const [name, fake, message] of [
    ['private DNS', { settings: { captive_portal_mode: '0' } }, /settings put global private_dns_mode off, then switch its Wi-Fi/],
    ['the connectivity check', { settings: { private_dns_mode: 'off' } }, /settings put global captive_portal_mode 0/],
    ['no such name', { storeAddress: null }, /start it with -dns-server 127\.0\.0\.1/],
    ['another address', { storeAddress: '93.184.215.14' }, /does not find mock-store\.golpo\.test at 10\.0\.2\.2/],
  ]) {
    await t.test(name, async () => {
      const r = await onEmulator(name, { fake });
      assert.equal(r.status, 2, r.output);
      assert.match(r.output, message);
      assert.doesNotMatch(r.output, /pretend build/);
      assert.deepEqual(services(r), ['store start', 'dns start', 'dns stop', 'store stop']);
    });
  }
});

test('a store that is not healthy ends the run with its log, before the build and again before the install', async () => {
  const early = await onEmulator('store not healthy', { env: { FAKE_SERVICES: 'store-start-fails' } });
  assert.equal(early.status, 1, early.output);
  assert.match(early.output, /the log of the store follows/);
  assert.match(early.output, /the mock store is not healthy.*no journey was run/);
  assert.doesNotMatch(early.output, /pretend build/);
  assert.ok(early.files.includes('store-service.log'));
  const late = await onEmulator('store dies during the build', { env: { FAKE_SERVICES: 'store-health-fails' } });
  assert.equal(late.status, 1, late.output);
  assert.match(late.output, /pretend build[^]*the log of the store follows/);
  assert.deepEqual(services(late), everyService);
  for (const r of [early, late]) {
    assert.ok(!r.has('install'));
    assert.doesNotMatch(r.output, /^(PASS|FAIL) mock-store/m);
  }
});

test('a store that ran before is not stopped', async () => {
  const r = await onEmulator('store runs already', { env: { FAKE_SERVICES: 'store-start-runs' } });
  assert.equal(r.status, 2, r.output);
  assert.match(r.output, /already runs; .*make mock-store-emulator-down/);
  assert.deepEqual(services(r), ['store start']);
});

test('after a failed build, a failed journey and Ctrl-C the store is stopped and nothing stays installed', async (t) => {
  for (const [name, options, status] of [
    ['a failed build', { env: { FAKE_BUILD_STATUS: '3' } }, 1],
    ['a failed journey', { fake: { results: { 'mock-store': 'fail' } } }, 1],
    ['Ctrl-C in the journey', { fake: { results: { 'mock-store': 'hang' } }, interruptAt: 'hanging' }, 130],
    ['Ctrl-C in the install', { fake: { installHangs: true }, interruptAt: 'hanging' }, 130],
    ['Ctrl-C while the store starts', { env: { FAKE_SERVICES: 'store-start-hangs' }, interruptAt: 'hanging' }, 130],
  ]) {
    await t.test(name, async () => {
      const r = await onEmulator(name, options);
      assert.equal(r.status, status, r.output);
      assert.equal(r.installed, false);
      assert.equal(services(r).at(-1), 'store stop');
    });
  }
});

test('a store that cannot be stopped is said and is no good run', async () => {
  const r = await onEmulator('store stays', { env: { FAKE_SERVICES: 'store-stop-fails' } });
  assert.equal(r.status, 1, r.output);
  assert.match(r.output, /^FAIL: store: not healthy.*run make mock-store-emulator-down$/ms);
});

test("the store gets neither the caller's control token nor the network, and a refused peer is said", async () => {
  const r = await onEmulator('store peers', { env: { MOCK_STORE_CONTROL_TOKEN: 'golpo-mock-store-control', MOCK_STORE_ALLOW_NETWORK: '1', FAKE_PEER: '192.168.1.5' } });
  assert.equal(r.status, 0, r.output);
  for (const log of ['store-service.log', 'store-dns.log']) {
    assert.match(r.output, new RegExp(`${log}: refused a connection from 192\\.168\\.1\\.5, which is not this computer`));
    assert.match(readFileSync(join(r.out, log), 'utf8'), /token [0-9a-f]{64}, network no/);
  }
  assert.doesNotMatch((await onEmulator('no peers')).output, /refused a connection/);
});

test('--clean refuses the wrong kind of device and removes nothing', async () => {
  const props = { 'ro.boot.qemu': '1' };
  for (const [name, options, message] of [
    ['clean an emulator without TARGET', { fake: { props } }, /this is an emulator/],
    ['clean something only called an emulator', { fake: { ...EMULATOR, props: {} }, env: { TARGET: 'emulator', ONLY: '' } }, /does not say that it is an emulator/],
  ]) {
    const r = await e2e(name, { ...options, args: ['--clean'], left: true });
    assert.equal(r.status, 2, r.output);
    assert.match(r.output, message);
    assert.ok(!r.has('uninstall'));
    assert.equal(r.installed, true);
  }
  const r = await onEmulator('clean the emulator', { args: ['--clean'], left: true });
  assert.equal(r.installed, false, r.output);
  assert.deepEqual(services(r), []);
});

test('without TARGET=emulator no store is started and the build trusts none', async () => {
  const r = await e2e('no store');
  assert.deepEqual(services(r), []);
  assert.match(r.output, /store build: no/);
});

test('only a debug build gets the development defines', () => {
  const script = readFileSync(join(repoRoot, 'tools/e2e-android/build.sh'), 'utf8').replace(/^#.*$/gm, '');
  assert.match(script, /if \[\[ "\$\{E2E_MOCK_STORE:-\}" == 1 \]\]; then\n {2}if \[\[ "\$MODE" != debug \]\]; then/);
  // Who may ask for them at all: packages/golpo_plugin_host/test/dev/dev_build_users_test.dart.
  const refused = spawnSync('bash', [join(repoRoot, 'tools/e2e-android/build.sh')], { encoding: 'utf8', env: { ...process.env, ANDROID_HOME: sdk, MODE: 'profile', E2E_MOCK_STORE: '1' } });
  assert.equal(refused.status, 2, refused.stderr);
  assert.match(refused.stderr, /only a debug build can trust the mock store/);
});

test("over all runs, no call names the listener's Golpo except the read-only version query", () => {
  assert.ok(everyRun.length >= 20);
  const mentions = new RegExp(`${LISTENER_IDS[0].replaceAll('.', '\\.')}(?!\\.e2e\\b|\\.MainActivity\\b)`);
  let queries = 0;
  for (const { name, calls } of everyRun) {
    for (const call of calls) {
      const text = call.join(' ');
      if (!mentions.test(text)) continue;
      assert.ok(LISTENER_IDS.some((id) => text.endsWith(` shell dumpsys package ${id}`)), `${name}: adb ${text}`);
      queries++;
    }
    for (const call of calls.filter((c) => ['uninstall', 'install'].includes(c[2]))) {
      assert.equal(call.length, 4, `${name}: ${call.join(' ')}`);
      if (call[2] === 'uninstall') assert.equal(call[3], TEST_ID);
    }
  }
  assert.ok(queries > 20);
});

test('the allowlist refuses everything else, word for word', () => {
  const refused = [
    ['uninstall', 'me.nafiulis.golpo'],
    ['uninstall', '-k', TEST_ID],
    ['install', '-r', '/x.apk'],
    ['install', '/other.apk'],
    ['shell', 'pm clear me.nafiulis.golpo'],
    ['shell', `pm clear ${TEST_ID}`],
    ['shell', `am force-stop ${TEST_ID}; pm uninstall me.nafiulis.golpo`],
    ['shell', 'am force-stop me.nafiulis.golpo.open'],
    ['shell', `run-as me.nafiulis.golpo cat files/e2e/a.json`],
    ['shell', `run-as ${TEST_ID} cat files/e2e/../../x.json`],
    ['shell', `run-as ${TEST_ID} cat files/e2e/a.json; id`],
    ['shell', `run-as ${TEST_ID} sh -c 'echo 1 ok; id > files/e2e/fault-answer'`],
    ['shell', `run-as ${TEST_ID} sh -c 'echo 100 ok > files/e2e/fault-answer'`],
    ['shell', `run-as ${TEST_ID} sh -c 'echo 1 ok > files/e2e/journey'`],
    ['shell', 'dumpsys package'],
    ['shell', 'dumpsys package com.example'],
    ['shell', 'settings put global stay_on_while_plugged_in 3'],
    ['shell', 'settings put global private_dns_mode off'],
    ['shell', 'settings get global adb_enabled'],
    ['shell', 'getprop'],
    ['shell', 'ping -c 1 -W 2 example.com'],
    ['shell', 'screencap -p'],
    ['exec-out', 'screencap', '-p'],
    ['shell', `dumpsys package ${TEST_ID}`, 'extra'],
    ['logcat', '-d'],
    ['logcat', '-c'],
    ['logcat', '-d', '--pid=0'],
    ['reboot'],
    ['push', 'a', 'b'],
    ['root'],
  ];
  for (const args of refused) assert.equal(isAllowed(args, '/x.apk'), false, args.join(' '));
  assert.equal(isAllowed(['install', '/x.apk'], '/x.apk'), true);
  assert.equal(isAllowed(['install', undefined], undefined), false);
});

// ---------------------------------------------------------------- the build

const gradle = readFileSync(join(repoRoot, 'app/android/app/build.gradle.kts'), 'utf8');

test('the test copy has its own id, name and callback scheme, and exists only for this tool and never in release builds', () => {
  const flavour = /create\("e2e"\) \{([^}]*)\}/.exec(gradle)[1];
  assert.match(flavour, new RegExp(`applicationId = "${TEST_ID.replaceAll('.', '\\.')}"`));
  assert.match(flavour, /resValue\("string", "app_name", "Golpo test"\)/);
  assert.match(flavour, /"golpo-e2e-plugin"/);
  assert.match(gradle, /if \(isE2e != golpoE2e \|\| \(isE2e && variant\.buildType !in listOf\("debug", "profile"\)\)\) variant\.enable = false/);
  assert.match(gradle, /val golpoE2e: Boolean = dartDefines\["GOLPO_E2E"\] == "true"/);
  assert.ok(!LISTENER_IDS.includes(TEST_ID));
});

test('no other build script, workflow or make target can build it', () => {
  assert.ok(!readFileSync(join(repoRoot, 'tools/lib/flavour.sh'), 'utf8').includes('e2e'));
  const uses = [];
  const walk = (dir) => {
    for (const e of readdirSync(join(repoRoot, dir), { withFileTypes: true })) {
      if (['node_modules', 'test', 'build', '.dart_tool'].includes(e.name)) continue;
      const path = `${dir}/${e.name}`;
      if (e.isDirectory()) walk(path);
      else if (/GOLPO_E2E|--flavor e2e/.test(readFileSync(join(repoRoot, path), 'utf8'))) uses.push(path);
    }
  };
  for (const dir of ['tools', '.github', 'app/lib']) if (existsSync(join(repoRoot, dir))) walk(dir);
  assert.deepEqual(uses.sort(), ['tools/e2e-android/build.sh', 'tools/e2e-ios/build.sh']);
});

test('the test copy is the open edition without a releases repository, on both platforms', () => {
  for (const script of ['tools/e2e-android/build.sh', 'tools/e2e-ios/build.sh']) {
    const text = readFileSync(join(repoRoot, script), 'utf8').replace(/^#.*$/gm, '');
    assert.match(text, /--dart-define=GOLPO_FLAVOUR=open/, script);
    assert.doesNotMatch(text, /GOLPO_RELEASES_REPO|flavour_defines/, script);
  }
});

test('the script and the app name the same journeys in the same order, and the same id', () => {
  const read = (path) => readFileSync(join(repoRoot, 'app/integration_test/e2e', path), 'utf8');
  assert.deepEqual([...read('journeys.dart').matchAll(/^ {2}'([a-z0-9-]+)': Journey\(/gm)].map((m) => m[1]), JOURNEYS.map((j) => j.name));
  assert.ok(read('environment.dart').includes(`testCopyId = '${TEST_ID}'`));
});

test('listening runs on both platforms: on Android it first shows that nothing starts by itself', () => {
  assert.equal(JOURNEYS.find((j) => j.name === 'listening').skip, undefined);
});

test('listening: the build gets a voice, and nobody but a person gives the microphone permission', async () => {
  const speech = 'packages/golpo_core/test/fixtures/listening/speech';
  const r = await e2e('listening', { env: { ONLY: 'listening' } });
  assert.equal(r.status, 0, r.output);
  const made = (run) => Object.keys(JSON.parse(run.output.match(/^made: (.*)$/m)[1]));
  assert.deepEqual(made(r), [`${speech}-1.wav`, `${speech}-2.wav`]);
  assert.ok(!r.calls.some((c) => c.join(' ').includes('RECORD_AUDIO')));
  const loads = await e2e('listening with data', { env: { ONLY: 'listening', SPEECH_DATA: '1' } });
  assert.equal(loads.status, 0, loads.output);
  assert.deepEqual(made(loads), [`${speech}-1.wav`, `${speech}-2.wav`, `${speech}-data`]);
  assert.ok(!loads.calls.some((c) => c.join(' ').includes('RECORD_AUDIO')));
  assert.deepEqual(made(await e2e('no voice needed')), []);
  for (const [value, message] of [['1', /SPEECH_DATA=1 is for the journey listening/], ['yes', /SPEECH_DATA=1 or nothing/]]) {
    const refused = await e2e('SPEECH_DATA refused', { env: { SPEECH_DATA: value } });
    assert.equal(refused.status, 2, refused.output);
    assert.match(refused.output, message);
  }
});

test('the fixtures hold the files the journeys read, and nothing private', () => {
  const names = Object.keys(collectFixtures());
  for (const f of ['packages/golpo_core/test/fixtures/audio/chapters.m4b', 'packages/golpo_core/test/fixtures/audio/chapters.mp3', 'packages/golpo_core/test/fixtures/companion/dracula-shortened.epub', 'packages/golpo_core/test/fixtures/listening/journey.txt', 'packages/golpo_plugin_host/test/fixtures/conformance/plugin.js', 'app/assets/fonts/Inter.ttf']) assert.ok(names.includes(f), f);
  assert.ok(names.every((n) => /^(app\/(assets\/fonts|android\/app\/src\/main\/res\/xml)|packages\/[a-z_]+\/test\/fixtures)\//.test(n)));
});

test('the shortened Dracula is what its script writes, and says that it is not a Gutenberg file', () => {
  assert.equal(HEADINGS.length, 27);
  const file = readFileSync(join(repoRoot, 'packages/golpo_core/test/fixtures/companion/dracula-shortened.epub'));
  assert.ok(file.equals(draculaShortened()));
  assert.ok(file.includes('It does not come from Project Gutenberg.'));
});
