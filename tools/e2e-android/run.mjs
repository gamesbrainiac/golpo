// `make e2e-android`: the device journeys on the attached Android tablet or phone, in a separate test copy of
// the app that is removed afterwards (bootstrap-foundation task 7.21; docs/device-tests.md).
//
//   TARGET=emulator   the journeys that need the mock store, on a running emulator (without it: on a tablet or phone).
//                     The run starts the store and its DNS responder on this computer and stops them at the end
//   DEVICE=<serial>   which device, when several are attached
//   ONLY=a,b          only these journeys (tools/e2e-android/journeys.mjs)
//   MODE=profile      a profile build: compiled code, as fast as a release; only the journeys marked
//                     `profile` in journeys.mjs, which are the ones that measure
//   SPEECH_DATA=1     the journey `listening` waits until somebody has allowed "Golpo test" the microphone on the
//                     device, and may load Android's language data for speech recognition there
//   KEEP=1            leave the test copy installed (make e2e-android-clean removes it)
//   --clean           only remove a test copy an interrupted run left behind
//
// It runs on a developer's machine only, never on a CI service. It changes no device setting: the test copy
// keeps its own window lit (app/android/app/src/e2e). Exit status: 0 every journey passed and the listener's
// Golpo is unchanged, 1 something failed, 2 refused, 130 interrupted.
//
// The part it shares with `make e2e-ios` is runner.mjs. For the tests: E2E_BUILD (a program in place of build.sh),
// E2E_SAY (tools/e2e-ios/speech.mjs), E2E_APK, E2E_OUT, E2E_POLL_MS, E2E_LIMIT_MS.
import { copyFileSync, existsSync, mkdirSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { join } from 'node:path';
import { makeSpeech } from '../e2e-ios/speech.mjs';
import { Device, EMULATOR, LISTENER_IDS, requireTestApk, TABLET, TEST_ID } from './adb.mjs';
import { repoRoot } from './fixtures.mjs';
import { MockStore } from './mock-store.mjs';
import { chooseJourneys, command, conclude, E2eError, Interrupted, POLL_MS, refuseOnCi, run, runJourneys, say } from './runner.mjs';

const env = process.env;
const MODE = env.MODE || 'debug';
const TARGET = env.TARGET || TABLET;
const BUILT_APK = env.E2E_APK ?? join(repoRoot, `app/build/app/outputs/flutter-apk/app-e2e-${MODE}.apk`);
const OUT = env.E2E_OUT ?? join(repoRoot, 'build/e2e-android');

function tools() {
  const sdk = [env.ANDROID_HOME, env.ANDROID_SDK_ROOT, join(homedir(), 'Library/Android/sdk'), join(homedir(), 'Android/Sdk')].find((d) => d && existsSync(d));
  if (!sdk) throw new E2eError('refused: Android SDK not found (set ANDROID_HOME)', 2);
  const adb = join(sdk, 'platform-tools/adb');
  if (!existsSync(adb)) throw new E2eError('refused: adb not found in the Android SDK (platform-tools)', 2);
  const versions = existsSync(join(sdk, 'build-tools')) ? readdirSync(join(sdk, 'build-tools')) : [];
  const aapt2 = versions
    .sort((a, b) => b.localeCompare(a, 'en', { numeric: true }))
    .map((v) => join(sdk, 'build-tools', v, 'aapt2'))
    .find((p) => existsSync(p));
  if (!aapt2) throw new E2eError('refused: aapt2 not found in the Android SDK (build-tools), so the APK cannot be checked', 2);
  return { adb, aapt2 };
}

/** The voice of the journey `listening`: from a Mac only. Without it the journey says that nothing was recognised. */
async function voice(signal) {
  if (process.platform === 'darwin' || env.E2E_SAY) return makeSpeech(join(OUT, 'speech'), signal);
  say('no voice for the journey listening: it is made on a Mac only');
  return {};
}

async function versions(device, options) {
  const out = {};
  for (const id of LISTENER_IDS) out[id] = await device.installed(id, options);
  return out;
}

/** After an interruption: looks once more, in case the device was still finishing an install, and removes that too. */
async function settledGone(device, failure, options) {
  if (!(failure instanceof Interrupted)) return true;
  await new Promise((resolve) => setTimeout(resolve, POLL_MS));
  return (await device.installed(TEST_ID, options)) === null || device.uninstall(options);
}

async function clean(device) {
  if ((await device.installed(TEST_ID)) === null) return say(`${TEST_ID} is not installed; nothing to remove`);
  if (!(await device.uninstall())) throw new E2eError(`${TEST_ID} ("Golpo test") could not be removed; uninstall it on the device`);
  say(`removed ${TEST_ID}`);
}

async function main(signal) {
  refuseOnCi();
  if (MODE !== 'debug' && MODE !== 'profile') throw new E2eError(`refused: MODE is debug or profile, not ${MODE}`, 2);
  if (TARGET !== TABLET && TARGET !== EMULATOR) throw new E2eError(`refused: TARGET is tablet or emulator, not ${TARGET}`, 2);
  const emulator = TARGET === EMULATOR;
  if (emulator && MODE !== 'debug') throw new E2eError('refused: only a debug build can trust the mock store, so TARGET=emulator has no MODE', 2);
  const chosen = chooseJourneys(emulator ? 'emulator' : 'android', MODE);
  const listening = chosen.run.find((j) => j.name === 'listening');
  if (env.SPEECH_DATA && env.SPEECH_DATA !== '1') throw new E2eError(`refused: SPEECH_DATA=1 or nothing, not SPEECH_DATA=${env.SPEECH_DATA}`, 2);
  if (env.SPEECH_DATA && !listening) throw new E2eError('refused: SPEECH_DATA=1 is for the journey listening, which this run leaves out', 2);
  if (env.SPEECH_DATA) chosen.run = chosen.run.map((j) => (j === listening ? { ...j, minutes: j.minutes + 8 } : j));
  const { adb, aapt2 } = tools();
  const device = new Device({ adb, aapt2, kind: TARGET, signal });
  await device.choose(env.DEVICE);
  if (process.argv.includes('--clean')) {
    await device.confirmKind();
    return void (await clean(device));
  }

  rmSync(OUT, { recursive: true, force: true });
  mkdirSync(OUT, { recursive: true });
  if (!emulator) return journeysOn(device, { aapt2, chosen, listening, signal });
  await device.confirmKind();
  const store = new MockStore({ signal, out: OUT });
  let problems;
  try {
    await store.start();
    await device.requireStoreName();
    await journeysOn(device, { aapt2, chosen, listening, signal, store });
  } finally {
    problems = await store.stop();
    for (const p of problems) console.error(`FAIL: ${p}`);
  }
  if (problems.length > 0) process.exitCode = 1;
}

/** Builds the test copy, installs it, runs the journeys and removes it. `store`: the mock store they need, if any. */
async function journeysOn(device, { aapt2, chosen, listening, signal, store }) {
  const speech = listening ? await voice(signal) : {};
  say(`building the test copy (${MODE}${store ? ', for the mock store' : ''})`);
  const built = await run(env.E2E_BUILD ?? join(repoRoot, 'tools/e2e-android/build.sh'), [], { signal, inherit: true, env: { ...env, MODE, E2E_MOCK_STORE: store ? '1' : '', E2E_MADE_FIXTURES: JSON.stringify(speech) } });
  if (built.status !== 0 || !existsSync(BUILT_APK)) throw new E2eError('the test copy could not be built (see above)');
  // Its own copy, so nothing can put another APK in its place between the check and the install.
  const apk = join(OUT, 'golpo-test.apk');
  copyFileSync(BUILT_APK, apk);
  requireTestApk(aapt2, apk);
  say(`the APK is ${TEST_ID} ("Golpo test")`);

  await device.confirmKind();
  await store?.requireHealthy();
  const before = await versions(device);
  for (const id of LISTENER_IDS) say(`before: ${id}: ${before[id] ?? 'not installed'}`);

  let failure = null;
  let failed = 0;
  let touched = false;
  try {
    if ((await device.installed(TEST_ID)) !== null) {
      say('removing the test copy of an earlier run');
      if (!(await device.uninstall())) throw new E2eError(`${TEST_ID} of an earlier run could not be removed; uninstall "Golpo test" on the device`);
    }
    touched = true;
    await device.install(apk);
    if ((await device.sdk()) >= 33) await device.allowNotifications();
    // The journeys of the mock store each begin with an app that was never opened.
    const renew = async () => {
      if (!(await device.uninstall())) throw new E2eError('the test copy of the journey before could not be removed');
      await device.install(apk);
      if ((await device.sdk()) >= 33) await device.allowNotifications();
    };
    failed = await runJourneys(device, chosen, 'android', OUT, store?.around(device, renew));
  } catch (e) {
    failure = e;
  }

  // From here on nothing is interrupted: a second Ctrl-C does not stop the clean-up.
  const problems = [];
  const cleanup = { cleanup: true };
  if (touched) {
    try {
      if (env.KEEP === '1') {
        await device.stop(cleanup);
        say(`KEEP=1: ${TEST_ID} ("Golpo test") stays installed; remove it with make e2e-android-clean`);
      } else if ((await device.uninstall(cleanup)) && (await settledGone(device, failure, cleanup))) {
        say(`removed ${TEST_ID}`);
      } else {
        throw new E2eError('still installed');
      }
    } catch (e) {
      problems.push(`${TEST_ID} ("Golpo test") may still be installed (${e.message}); reconnect the device and run make e2e-android-clean`);
    }
  }
  try {
    const after = await versions(device, cleanup);
    for (const id of LISTENER_IDS) {
      if (after[id] === before[id]) say(`after: ${id}: unchanged`);
      else problems.push(`THE INSTALLED ${id} CHANGED DURING THE RUN. Before: ${before[id] ?? 'not installed'}. After: ${after[id] ?? 'not installed'}. This tool never installs or removes it; find out what did before running again`);
    }
  } catch (e) {
    problems.push(`could not confirm that the listener's Golpo is unchanged (${e.message}); reconnect the device and look`);
  }
  conclude({ chosen, failed, failure, problems, logs: env.E2E_OUT ? OUT : 'build/e2e-android/' });
}

await command('e2e-android', main);
