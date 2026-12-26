// `make e2e-android`: the device journeys on the attached Android tablet or phone, in a separate test copy of
// the app that is removed afterwards (bootstrap-foundation task 7.21; docs/device-tests.md).
//
//   DEVICE=<serial>   which device, when several are attached
//   ONLY=a,b          only these journeys (tools/e2e-android/journeys.mjs)
//   MODE=profile      a profile build: compiled code, as fast as a release; only the journeys marked
//                     `profile` in journeys.mjs, which are the ones that measure
//   KEEP=1            leave the test copy installed (make e2e-android-clean removes it)
//   --clean           only remove a test copy an interrupted run left behind
//
// It runs on a developer's machine only, never on a CI service. It changes no device setting: the test copy
// keeps its own window lit (app/android/app/src/e2e). Exit status: 0 every journey passed and the listener's
// Golpo is unchanged, 1 something failed, 2 refused, 130 interrupted.
//
// For the tests: E2E_BUILD (a program in place of build.sh), E2E_APK, E2E_OUT, E2E_POLL_MS, E2E_LIMIT_MS.
import { copyFileSync, existsSync, mkdirSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { join } from 'node:path';
import { Device, E2eError, Interrupted, LISTENER_IDS, requireTestApk, run, TEST_ID } from './adb.mjs';
import { repoRoot } from './fixtures.mjs';
import { JOURNEYS } from './journeys.mjs';

const env = process.env;
const say = (line) => console.log(line);
const MODE = env.MODE || 'debug';
const BUILT_APK = env.E2E_APK ?? join(repoRoot, `app/build/app/outputs/flutter-apk/app-e2e-${MODE}.apk`);
const OUT = env.E2E_OUT ?? join(repoRoot, 'build/e2e-android');
const POLL_MS = Number(env.E2E_POLL_MS ?? 2000);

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

function chosenJourneys() {
  if (MODE !== 'debug' && MODE !== 'profile') throw new E2eError(`refused: MODE is debug or profile, not ${MODE}`, 2);
  const only = (env.ONLY ?? '').split(',').map((s) => s.trim()).filter(Boolean);
  const unknown = only.filter((n) => !JOURNEYS.some((j) => j.name === n));
  if (unknown.length > 0) throw new E2eError(`refused: no journey named ${unknown.join(', ')}; there are ${JOURNEYS.map((j) => j.name).join(', ')}`, 2);
  const chosen = only.length > 0 ? JOURNEYS.filter((j) => only.includes(j.name)) : JOURNEYS;
  if (MODE === 'debug') return chosen;
  const debugOnly = chosen.filter((j) => !j.profile).map((j) => j.name);
  if (only.length > 0 && debugOnly.length > 0) throw new E2eError(`refused: ${debugOnly.join(', ')} not made for MODE=profile`, 2);
  return chosen.filter((j) => j.profile);
}

const sleep = (ms, signal) =>
  new Promise((resolve, reject) => {
    if (signal.aborted) return reject(new Interrupted());
    const stop = () => (clearTimeout(timer), reject(new Interrupted()));
    const timer = setTimeout(() => (signal.removeEventListener('abort', stop), resolve()), ms);
    signal.addEventListener('abort', stop, { once: true });
  });

/** Runs one journey; answers { passed, why }. */
async function runJourney(device, { name, minutes }) {
  const started = Date.now();
  const limit = Number(env.E2E_LIMIT_MS ?? minutes * 60_000);
  await device.stop();
  await device.start(name);
  let pid = null;
  let gone = 0;
  let result = null;
  let why = '';
  while (result === null) {
    const text = await device.read(`${name}.json`);
    try {
      result = text && JSON.parse(text.toString('utf8'));
    } catch {
      result = null;
    }
    if (result) break;
    const now = await device.pid();
    pid = now ?? pid;
    gone = now ? 0 : gone + 1;
    if (gone >= 3) why = 'the test copy stopped by itself (see its device log)';
    if (Date.now() - started > limit) why = `no result after ${Math.round(limit / 60_000)} minutes`;
    if (why) break;
    await sleep(POLL_MS, device.signal);
  }
  pid ??= await device.pid();
  const save = async (file) => {
    const bytes = await device.read(file);
    if (bytes) writeFileSync(join(OUT, file), bytes);
  };
  await save(`${name}.log`);
  for (const picture of result?.pictures ?? []) {
    if (typeof picture === 'string' && picture.startsWith(`${name}-`) && /^[a-z0-9-]+\.png$/.test(picture)) await save(picture);
  }
  if (pid) writeFileSync(join(OUT, `${name}.device.log`), await device.log(pid));
  await device.stop();
  const passed = result?.passed === true;
  return { passed, why: passed ? '' : why || String(result?.summary ?? 'failed') };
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
  if (env.CI && env.CI !== 'false' && env.CI !== '0') throw new E2eError('refused: the device journeys never run on a CI service', 2);
  const journeys = chosenJourneys();
  const { adb, aapt2 } = tools();
  const device = new Device({ adb, aapt2, signal });
  await device.choose(env.DEVICE);
  if (process.argv.includes('--clean')) return void (await clean(device));

  rmSync(OUT, { recursive: true, force: true });
  mkdirSync(OUT, { recursive: true });
  say(`building the test copy (${MODE})`);
  const built = await run(env.E2E_BUILD ?? join(repoRoot, 'tools/e2e-android/build.sh'), [], { signal, inherit: true, env: { ...env, MODE } });
  if (built.status !== 0 || !existsSync(BUILT_APK)) throw new E2eError('the test copy could not be built (see above)');
  // Its own copy, so nothing can put another APK in its place between the check and the install.
  const apk = join(OUT, 'golpo-test.apk');
  copyFileSync(BUILT_APK, apk);
  requireTestApk(aapt2, apk);
  say(`the APK is ${TEST_ID} ("Golpo test")`);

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
    for (const journey of journeys) {
      const started = Date.now();
      let outcome;
      try {
        outcome = await runJourney(device, journey);
      } catch (e) {
        if (e instanceof Interrupted || !(e instanceof E2eError)) throw e;
        outcome = { passed: false, why: e.message };
      }
      const seconds = Math.round((Date.now() - started) / 1000);
      if (!outcome.passed) failed++;
      say(outcome.passed ? `PASS ${journey.name} (${seconds} s)` : `FAIL ${journey.name} (${seconds} s): ${device.redact(outcome.why).replace(/\s*\n\s*/g, ' ')}`);
    }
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
  for (const p of problems) console.error(`FAIL: ${p}`);
  say(`logs and pictures: ${env.E2E_OUT ? OUT : 'build/e2e-android/'}`);
  if (failure) throw failure;
  if (failed > 0) throw new E2eError(`${failed} of ${journeys.length} journeys failed`);
  if (problems.length > 0) process.exitCode = 1;
  else say(`all ${journeys.length} journeys passed`);
}

const controller = new AbortController();
for (const name of ['SIGINT', 'SIGTERM', 'SIGHUP']) {
  process.on(name, () => {
    if (!controller.signal.aborted) console.error('interrupted: cleaning up, please wait');
    controller.abort();
  });
}
try {
  await main(controller.signal);
} catch (e) {
  console.error(e instanceof E2eError ? `e2e-android: ${e.message}` : e);
  process.exitCode = e instanceof E2eError ? e.code : 1;
}
