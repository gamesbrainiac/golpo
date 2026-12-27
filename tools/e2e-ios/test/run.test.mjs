// `make e2e-ios` against a pretend `xcrun simctl`: every refusal, every way a run can end, and the one rule that
// matters most, checked after EVERY run in this file: the simulators the owner made are there as before, the open one
// still open, and no call named one. The build script runs with a pretend flutter. No Xcode, no simulator, no build.
import assert from 'node:assert/strict';
import { spawn, spawnSync } from 'node:child_process';
import { chmodSync, cpSync, existsSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { after, test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { TEST_ID as ANDROID_TEST_ID } from '../../e2e-android/adb.mjs';
import { repoRoot } from '../../e2e-android/fixtures.mjs';
import { JOURNEYS } from '../../e2e-android/journeys.mjs';
import { isAllowed, pickModel, TEST_ID } from '../simctl.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const root = mkdtempSync(join(tmpdir(), 'golpo-e2e-ios-test-'));
after(() => rmSync(root, { recursive: true, force: true }));

const bin = join(root, 'bin');
mkdirSync(bin);
const program = (path, text) => (writeFileSync(path, text), chmodSync(path, 0o755));
program(join(bin, 'xcrun'), `#!/bin/sh\nexec "${process.execPath}" "${join(here, 'fake-xcrun.mjs')}" "$@"\n`);
// The pretend app's Info.plist is a text file holding its bundle id.
program(join(bin, 'plutil'), '#!/bin/sh\nfor f; do :; done\ncat "$f"\n');
program(
  join(root, 'build.sh'),
  '#!/bin/sh\necho "pretend build"\n[ "${FAKE_BUILD_STATUS:-0}" = 0 ] || exit 3\nmkdir -p "$E2E_APP"\nprintf %s "$FAKE_APP_ID" > "$E2E_APP/Info.plist"\n',
);

// A pretend `say`: writes the file named after -o.
program(
  join(root, 'say'),
  '#!/bin/sh\n[ -z "$FAKE_SAY_FAILS" ] || { echo "Voice not found" >&2; exit 1; }\nwhile [ $# -gt 0 ]; do [ "$1" = -o ] && printf RIFF > "$2"; shift; done\necho x >> "$FAKE_STATE/said"\n[ "$(wc -l < "$FAKE_STATE/said")" -gt "${FAKE_SAY_STUCK:-0}" ] || exec sleep 30\n',
);

const RUNTIME = 'com.apple.CoreSimulator.SimRuntime.iOS-27-2';
const phone = (name) => ({ name, productFamily: 'iPhone', identifier: `com.apple.CoreSimulator.SimDeviceType.${name.replaceAll(' ', '-')}` });
const RUNTIMES = [
  { identifier: `${RUNTIME}-Special`, version: '27.2', isAvailable: true, supportedDeviceTypes: [phone('iPhone Duo')] },
  { identifier: RUNTIME, version: '27.2', isAvailable: true, supportedDeviceTypes: [phone('iPhone 18 Pro'), phone('iPhone 16'), phone('iPhone 17')] },
];
const OPEN = 'AAAAAAAA-0000-0000-0000-000000000001';
const OWNERS = [
  { udid: OPEN, name: 'iPhone 17', state: 'Booted' },
  { udid: 'AAAAAAAA-0000-0000-0000-000000000002', name: 'Golpo test', state: 'Shutdown' },
  { udid: 'AAAAAAAA-0000-0000-0000-000000000003', name: 'Golpo test e2e-ios 1', state: 'Booted' },
];
const LEFT = { udid: 'BBBBBBBB-0000-0000-0000-000000000001', name: 'Golpo test e2e-ios 99999999 0123456789ab', state: 'Booted' };

let runs = 0;

async function e2e({ appId = TEST_ID, fake = {}, env = {}, args = [], others = [], interruptAt = null } = {}) {
  const state = join(root, `run-${++runs}`);
  const out = join(state, 'out');
  mkdirSync(state);
  writeFileSync(join(state, 'calls'), '');
  writeFileSync(join(state, 'runtimes.json'), JSON.stringify(RUNTIMES));
  writeFileSync(join(state, 'devices.json'), JSON.stringify({ [RUNTIME]: [...OWNERS, ...others] }));
  const base = { ...process.env };
  for (const key of ['CI', 'DEVICE', 'ONLY', 'KEEP', 'MODE', 'SPEECH_DATA']) delete base[key];
  const child = spawn(process.execPath, [join(here, '../run.mjs'), ...args], {
    env: {
      ...base,
      PATH: `${bin}:${base.PATH}`,
      E2E_HOST: 'darwin',
      E2E_BUILD: join(root, 'build.sh'),
      E2E_SAY: join(root, 'say'),
      E2E_OUT: out,
      E2E_POLL_MS: '5',
      ONLY: 'playback,estimate',
      FAKE_APP_ID: appId,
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
  const devices = Object.values(JSON.parse(readFileSync(join(state, 'devices.json'), 'utf8'))).flat();
  // The rule, for every run of this file.
  assert.deepEqual(devices.filter((d) => OWNERS.some((o) => o.udid === d.udid)), OWNERS, output);
  for (const call of calls) {
    assert.ok(!OWNERS.some((o) => call.includes(o.udid)), `named the owner's: ${call.join(' ')}`);
    assert.ok(!call.some((a) => ['booted', 'all', 'unavailable', 'erase'].includes(a)), call.join(' '));
  }
  const left = devices.filter((d) => !OWNERS.some((o) => o.udid === d.udid));
  const fixtures = existsSync(join(state, 'fixtures')) ? readFileSync(join(state, 'fixtures'), 'utf8').split('\n') : [];
  return { status, output, left, fixtures, verbs: calls.map((c) => c[1]), calls, files: existsSync(out) ? readdirSync(out).sort() : [] };
}

test('a good run: one PASS line per journey, logs and pictures, its simulator made, started and deleted', async () => {
  const r = await e2e();
  assert.equal(r.status, 0, r.output);
  assert.match(r.output, /made the simulator "Golpo test e2e-ios \d+ [0-9a-f]{12}" \(iPhone 17, iOS 27\.2\)/);
  assert.match(r.output, /^PASS playback \(\d+ s\)$/m);
  assert.match(r.output, /^PASS estimate \(\d+ s\)$/m);
  assert.match(r.output, /removed the simulator "Golpo test/);
  assert.match(r.output, /^all 2 journeys passed$/m);
  assert.deepEqual(r.left, []);
  assert.deepEqual(r.files, ['Runner.app', 'estimate-end.png', 'estimate.device.log', 'estimate.log', 'fixtures.json', 'playback-end.png', 'playback.device.log', 'playback.log']);
  const order = ['create', 'boot', 'bootstatus', 'install', 'launch', 'shutdown', 'delete'].map((v) => r.verbs.indexOf(v));
  assert.deepEqual(order, [...order].sort((a, b) => a - b));
  assert.deepEqual(r.calls.find((c) => c[1] === 'create').slice(3), [phone('iPhone 17').identifier, RUNTIME]);
});

test('the whole list: every journey has a line, and one that cannot run here says why', async () => {
  const r = await e2e({ env: { ONLY: '' } });
  assert.equal(r.status, 0, r.output);
  const skipped = JOURNEYS.filter((j) => j.skip?.ios);
  assert.ok(skipped.length > 0);
  assert.deepEqual([...r.output.matchAll(/^PASS (\S+)/gm)].map((m) => m[1]), JOURNEYS.filter((j) => !j.skip?.ios).map((j) => j.name));
  for (const j of skipped) assert.ok(r.output.includes(`SKIP ${j.name}: ${j.skip.ios}\n`), j.name);
  assert.match(r.output, new RegExp(`all ${JOURNEYS.length - skipped.length} journeys passed, ${skipped.length} skipped`));
});

test('refused before a simulator is made', async (t) => {
  for (const [name, options, message] of [
    ['another host', { env: { E2E_HOST: 'linux' } }, /needs a Mac with Xcode, and this host is linux; on this machine use make e2e-android/],
    ['no Xcode', { fake: { xcode: 'none' } }, /Xcode is not installed or not selected; install Xcode, then run: sudo xcode-select/],
    ['no xcrun at all', { env: { PATH: '/nonexistent' } }, /Xcode is not installed or not selected/],
    ['the licence', { fake: { xcode: 'licence' } }, /licence is not accepted; run: sudo xcodebuild -license accept/],
    ['no runtime', { fake: { runtimes: [] } }, /no iOS simulator runtime .*run: xcodebuild -downloadPlatform iOS/],
    ['only an old runtime', { fake: { runtimes: [{ ...RUNTIMES[1], version: '15.5' }] } }, /no iOS simulator runtime \(iOS 16\.1 or newer\)/],
    ['a CI service', { env: { CI: 'true' } }, /never run on a CI service/],
    ['MODE=profile', { env: { MODE: 'profile' } }, /debug builds only, not MODE=profile/],
    ['SPEECH_DATA without its journey', { env: { SPEECH_DATA: '1' } }, /SPEECH_DATA=1 is for the journey listening/],
    ['another SPEECH_DATA', { env: { SPEECH_DATA: 'yes' } }, /SPEECH_DATA=1 or nothing/],
    ['an unknown journey', { env: { ONLY: 'nope' } }, /no journey named nope/],
    ['only a journey that cannot run here', { env: { ONLY: 'background-engine' } }, /nothing to run; background-engine is skipped here: .*WorkManager/],
    ["the listener's id in the app", { appId: 'me.nafiulis.golpo' }, /the built app is me\.nafiulis\.golpo, not the test copy/],
    ['an unreadable app', { appId: '' }, /bundle id of the built app could not be read/],
  ]) {
    await t.test(name, async () => {
      const r = await e2e(options);
      assert.equal(r.status, 2, r.output);
      assert.match(r.output, message);
      assert.deepEqual(r.verbs.filter((v) => v !== 'list'), []);
    });
  }
});

test('a failed build makes no simulator', async () => {
  const r = await e2e({ env: { FAKE_BUILD_STATUS: '3' } });
  assert.equal(r.status, 1);
  assert.match(r.output, /could not be built/);
  assert.ok(!r.verbs.includes('create'));
});

test('listening: the Mac reads the story for this run only, and the journey says under its result what ran', async () => {
  const line = 'real recognition: NOT RUN, support for "en" is deviceUnsupported';
  const r = await e2e({ env: { ONLY: 'listening' }, fake: { reports: { listening: [line, 7] } } });
  assert.equal(r.status, 0, r.output);
  assert.match(r.output, new RegExp(`^PASS listening \\(\\d+ s\\)\n  listening: ${line}\n`, 'm'));
  const fixtures = 'packages/golpo_core/test/fixtures/listening';
  for (const f of ['journey.txt', 'speech-1.wav', 'speech-2.wav']) assert.ok(r.fixtures.includes(`${fixtures}/${f}`), f);
  assert.ok(!existsSync(join(repoRoot, fixtures, 'speech-1.wav')));

  assert.ok(!(await e2e()).fixtures.some((f) => f.endsWith('speech-1.wav')), 'no other journey needs a voice');

  assert.ok(!r.fixtures.includes(`${fixtures}/speech-data`), 'no language data without SPEECH_DATA=1');
  const loads = await e2e({ env: { ONLY: 'listening', SPEECH_DATA: '1' } });
  assert.equal(loads.status, 0, loads.output);
  assert.ok(loads.fixtures.includes(`${fixtures}/speech-data`));

  const mute = await e2e({ env: { ONLY: 'listening', FAKE_SAY_FAILS: '1' } });
  assert.equal(mute.status, 1);
  assert.match(mute.output, /the Mac's voice "Samantha" could not read .*: Voice not found/);
  assert.ok(!mute.verbs.includes('create'));
});

test('a voice that does not end is tried once more', async () => {
  const env = { ONLY: 'listening', E2E_SAY_LIMIT_MS: '1500' };
  const once = await e2e({ env: { ...env, FAKE_SAY_STUCK: '1' } });
  assert.equal(once.status, 0, once.output);
  for (const n of [1, 2]) assert.ok(once.fixtures.some((f) => f.endsWith(`/speech-${n}.wav`)), `speech-${n}`);
  assert.doesNotMatch(once.output, /could not read/);
  const twice = await e2e({ env: { ...env, FAKE_SAY_STUCK: '2' } });
  assert.equal(twice.status, 1);
  assert.match(twice.output, /could not read .*: no end after 1\.5 seconds, 2 times/);
  assert.ok(!twice.verbs.includes('create'));
});

test('a failing journey: a FAIL line, the others still run, the simulator is deleted', async () => {
  const r = await e2e({ fake: { results: { playback: 'fail' } } });
  assert.equal(r.status, 1);
  assert.match(r.output, /^FAIL playback \(\d+ s\): Some tests failed\.$/m);
  assert.match(r.output, /^PASS estimate/m);
  assert.match(r.output, /1 of 2 journeys failed/);
  assert.deepEqual(r.left, []);
});

test('a test copy that dies, and one that never ends, are failures', async () => {
  const died = await e2e({ fake: { results: { playback: 'crash' } } });
  assert.match(died.output, /^FAIL playback .*stopped by itself/m);
  assert.match(died.output, /^PASS estimate/m);
  const hung = await e2e({ fake: { results: { estimate: 'hang' } }, env: { E2E_LIMIT_MS: '300' } });
  assert.match(hung.output, /^FAIL estimate .*no result/m);
  for (const r of [died, hung]) {
    assert.equal(r.status, 1);
    assert.deepEqual(r.left, []);
  }
});

test('a simulator that cannot be made, does not start or takes no app: said, and deleted', async () => {
  for (const [fake, message] of [
    [{ createFails: true }, /could not be made: Invalid device type/],
    // simctl failed after all but making it: found by its random name.
    [{ createSilent: true }, /could not be made: .*[\s\S]*removed the simulator|removed the simulator[\s\S]*could not be made/],
    [{ bootFails: true }, /did not start: Unable to boot device/],
    [{ installFails: true }, /could not be installed: .*IXErrorDomain/],
  ]) {
    const r = await e2e({ fake });
    assert.equal(r.status, 1, r.output);
    assert.match(r.output, message);
    assert.deepEqual(r.left, []);
  }
});

for (const [name, fake] of [
  ['a journey', { results: { playback: 'hang' } }],
  ['the start of the simulator', { bootHangs: true }],
]) {
  test(`Ctrl-C during ${name}: the simulator is deleted`, async () => {
    const r = await e2e({ fake, interruptAt: 'hanging' });
    assert.equal(r.status, 130, r.output);
    assert.match(r.output, /interrupted: cleaning up/);
    assert.match(r.output, /removed the simulator/);
    assert.deepEqual(r.left, []);
  });
}

test('a simulator that cannot be deleted fails the run and names the clean-up command', async () => {
  const r = await e2e({ fake: { stubborn: true } });
  assert.equal(r.status, 1);
  assert.match(r.output, /FAIL: the simulator of this run may still be there .*make e2e-ios-clean/);
});

test('KEEP=1 leaves the simulator; the next run says so and does not touch it', async () => {
  const kept = await e2e({ env: { KEEP: '1' } });
  assert.equal(kept.status, 0, kept.output);
  assert.match(kept.output, /make e2e-ios-clean removes it/);
  assert.equal(kept.left.length, 1);
  assert.equal(kept.left[0].state, 'Booted');
  const next = await e2e({ others: [LEFT] });
  assert.equal(next.status, 0, next.output);
  assert.match(next.output, /"Golpo test e2e-ios 99999999 0123456789ab" of an earlier run is still there/);
  assert.deepEqual(next.left, [LEFT]);
});

test('--clean deletes the simulators of ended runs, and leaves one of a run still going', async () => {
  const going = { udid: 'BBBBBBBB-0000-0000-0000-000000000002', name: `Golpo test e2e-ios ${process.pid} 0123456789ab`, state: 'Booted' };
  const r = await e2e({ args: ['--clean'], others: [LEFT, going] });
  assert.equal(r.status, 0, r.output);
  assert.deepEqual(r.left, [going]);
  assert.match(r.output, /removed the simulator "Golpo test e2e-ios 99999999/);
  assert.match(r.output, /left alone: .*still going/);
  assert.match((await e2e({ args: ['--clean'] })).output, /nothing to remove/);
});

test('the allowlist refuses everything else', () => {
  const mine = 'CCCCCCCC-0000-0000-0000-000000000001';
  const name = 'Golpo test e2e-ios 5 0123456789ab';
  const known = { mine: new Set([mine]), name, app: '/x.app' };
  const type = phone('iPhone 17').identifier;
  for (const args of [
    ['delete', OPEN],
    ['delete', 'all'],
    ['delete', 'unavailable'],
    ['delete', mine, OPEN],
    ['shutdown', 'all'],
    ['shutdown', 'booted'],
    ['boot', OPEN],
    ['erase', mine],
    ['erase', 'all'],
    ['install', mine, '/other.app'],
    ['install', OPEN, '/x.app'],
    ['uninstall', mine, TEST_ID],
    ['launch', mine, 'me.nafiulis.golpo'],
    ['launch', 'booted', TEST_ID],
    ['spawn', mine, 'sh'],
    ['spawn', mine, 'log', 'show', '--style', 'compact', '--last', '30m', '--predicate', 'processID == 0'],
    ['create', 'iPhone 17', type, RUNTIME],
    ['create', 'Golpo test e2e-ios 5 ba9876543210', type, RUNTIME],
    ['rename', mine, 'x'],
    ['list'],
    ['keychain', mine, 'reset'],
  ]) {
    assert.equal(isAllowed(args, known), false, args.join(' '));
  }
  assert.equal(isAllowed(['delete', mine], known), true);
  assert.equal(isAllowed(['create', name, type, RUNTIME], known), true);
  assert.equal(isAllowed(['install', mine, undefined], { ...known, app: undefined }), false);
});

test('the model: the newest iOS with a plain iPhone, whatever the order', () => {
  assert.equal(pickModel(RUNTIMES, '16.1').label, 'iPhone 17, iOS 27.2');
  const newer = { identifier: 'com.apple.CoreSimulator.SimRuntime.iOS-28-10', version: '28.10', isAvailable: true, supportedDeviceTypes: [phone('iPhone 9'), phone('iPhone 19')] };
  assert.equal(pickModel([...RUNTIMES, { ...newer, version: '28.9' }, newer], '16.1').label, 'iPhone 19, iOS 28.10');
  assert.equal(pickModel([...RUNTIMES, { ...newer, isAvailable: false }], '16.1').label, 'iPhone 17, iOS 27.2');
  assert.equal(pickModel([RUNTIMES[0]], '16.1').label, 'iPhone Duo, iOS 27.2');
  assert.equal(pickModel([{ ...RUNTIMES[1], identifier: 'com.apple.CoreSimulator.SimRuntime.tvOS-27-2' }], '16.1'), null);
});

// ---------------------------------------------------------------- the build

test('the build: a pretend flutter gets the test copy\'s id, name and defines, and the app leaves the shared folder', () => {
  const tree = join(root, 'tree');
  for (const file of ['tools/e2e-ios/build.sh', 'tools/lib/toolchain.sh', 'tools/versions.env']) cpSync(join(repoRoot, file), join(tree, file));
  mkdirSync(join(tree, 'app'));
  const fakeBin = join(root, 'flutter-bin');
  mkdirSync(fakeBin);
  program(
    join(fakeBin, 'flutter'),
    '#!/bin/sh\necho "$* | $FLUTTER_XCODE_GOLPO_BUNDLE_ID_SUFFIX | $FLUTTER_XCODE_GOLPO_DISPLAY_NAME" > "$FAKE_LOG"\n[ -z "$FAKE_NO_APP" ] || exit 0\nmkdir -p build/ios/iphonesimulator/Runner.app\n',
  );
  const log = join(root, 'flutter.log');
  const build = (extra) => spawnSync('bash', [join(tree, 'tools/e2e-ios/build.sh')], { encoding: 'utf8', env: { PATH: `${fakeBin}:/usr/bin:/bin`, HOME: root, FAKE_LOG: log, ...extra } });
  const r = build({});
  assert.equal(r.status, 0, r.stderr);
  const [args, suffix, label] = readFileSync(log, 'utf8').trim().split(' | ');
  assert.equal(`me.nafiulis.golpo${suffix}`, TEST_ID);
  assert.equal(label, 'Golpo test');
  assert.equal(
    args,
    'build ios --simulator --debug --flavor open --target integration_test/e2e/main.dart --dart-define=GOLPO_FLAVOUR=open --dart-define=GOLPO_E2E=true',
  );
  assert.ok(existsSync(join(tree, 'build/e2e-ios/Runner.app')));
  assert.ok(!existsSync(join(tree, 'app/build/ios/iphonesimulator/Runner.app')));
  const none = build({ FAKE_NO_APP: '1' });
  assert.equal(none.status, 1);
  assert.match(none.stderr, /the test copy was not found/);
});

test('one test copy: the same id as on Android, and the two Xcode settings the build sets are the ones that name an edition', () => {
  assert.equal(TEST_ID, ANDROID_TEST_ID);
  const settings = readFileSync(join(repoRoot, 'app/ios/Flutter/Open.xcconfig'), 'utf8');
  for (const s of ['GOLPO_BUNDLE_ID_SUFFIX', 'GOLPO_DISPLAY_NAME']) assert.match(settings, new RegExp(`^${s} = `, 'm'));
  assert.match(readFileSync(join(repoRoot, 'app/ios/Runner.xcodeproj/project.pbxproj'), 'utf8'), /PRODUCT_BUNDLE_IDENTIFIER = "me\.nafiulis\.golpo\$\(GOLPO_BUNDLE_ID_SUFFIX\)"/);
});
