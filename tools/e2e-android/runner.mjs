// What `make e2e-android` and `make e2e-ios` share: which journeys run, one journey from its start to its result
// file, the result lines, the time limits, Ctrl-C and the exit status. What differs is the target, an object with
//
//   signal                      aborted by Ctrl-C; every call but those of the clean-up ends with it
//   start(journey), stop()      start the test copy on a journey, stop it
//   read(file)                  a file of the journey's output folder as bytes, or null
//   pid()                       the process number of the running test copy, or null
//   log(pid)                    the system log lines of that process
//   redact(text)                `text` without what must not be printed
//
// (tools/e2e-android/adb.mjs and tools/e2e-ios/simctl.mjs). The app's side is app/integration_test/e2e/runner.dart.
//
// For the tests: E2E_POLL_MS, E2E_LIMIT_MS.
import { spawn } from 'node:child_process';
import { writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { JOURNEYS } from './journeys.mjs';

const env = process.env;
export const POLL_MS = Number(env.E2E_POLL_MS ?? 2000);
export const say = (line) => console.log(line);

/** A problem to show as it is, without a stack. `code` is the exit status. */
export class E2eError extends Error {
  constructor(message, code = 1) {
    super(message);
    this.code = code;
  }
}
export class Interrupted extends E2eError {
  constructor() {
    super('interrupted', 130);
  }
}

/**
 * Runs a program in a process group of its own, so a Ctrl-C in the terminal reaches this tool only, which then
 * ends the child (`signal`) and cleans up. Never rejects for an exit status.
 */
export function run(program, args, { signal, timeout, inherit = false, env: childEnv } = {}) {
  return new Promise((resolve, reject) => {
    if (signal?.aborted) return reject(new Interrupted());
    const child = spawn(program, args, { detached: true, env: childEnv ?? env, stdio: ['ignore', inherit ? 'inherit' : 'pipe', inherit ? 'inherit' : 'pipe'] });
    const out = [];
    const err = [];
    child.stdout?.on('data', (d) => out.push(d));
    child.stderr?.on('data', (d) => err.push(d));
    let timedOut = false;
    const end = () => {
      try {
        process.kill(-child.pid, 'SIGTERM');
      } catch {
        // Already gone.
      }
    };
    const timer = timeout && setTimeout(() => ((timedOut = true), end()), timeout);
    signal?.addEventListener('abort', end, { once: true });
    const done = () => {
      clearTimeout(timer);
      signal?.removeEventListener('abort', end);
    };
    child.on('error', (e) => (done(), reject(new E2eError(`could not run ${program}: ${e.code}`))));
    child.on('close', (status) => {
      done();
      if (signal?.aborted) return reject(new Interrupted());
      resolve({ status: timedOut ? null : status, timedOut, bytes: Buffer.concat(out), stderr: Buffer.concat(err).toString('utf8') });
    });
  });
}

/** Neither command may run where `CI` is set. */
export function refuseOnCi() {
  if (env.CI && env.CI !== 'false' && env.CI !== '0') throw new E2eError('refused: the device journeys never run on a CI service', 2);
}

/**
 * The journeys to run on `platform` ('android', 'ios' or 'emulator') in a build of `mode`, and those it cannot run (`skip` in
 * journeys.mjs): { run, skipped }. ONLY=a,b names some; naming only journeys that cannot run is refused, so a run
 * that tested nothing never looks like a good one. On the Android emulator only the journeys marked `emulator` run,
 * the ones that need the mock store.
 */
export function chooseJourneys(platform, mode = 'debug') {
  const only = (env.ONLY ?? '').split(',').map((s) => s.trim()).filter(Boolean);
  const unknown = only.filter((n) => !JOURNEYS.some((j) => j.name === n));
  if (unknown.length > 0) throw new E2eError(`refused: no journey named ${unknown.join(', ')}; there are ${JOURNEYS.map((j) => j.name).join(', ')}`, 2);
  let chosen = only.length > 0 ? JOURNEYS.filter((j) => only.includes(j.name)) : JOURNEYS;
  if (platform === 'emulator') {
    const others = chosen.filter((j) => !j.emulator).map((j) => j.name);
    if (only.length > 0 && others.length > 0) throw new E2eError(`refused: ${others.join(', ')} not made for TARGET=emulator, which runs the journeys that need the mock store`, 2);
    return { run: chosen.filter((j) => j.emulator), skipped: [] };
  }
  if (mode === 'profile') {
    const debugOnly = chosen.filter((j) => !j.profile).map((j) => j.name);
    if (only.length > 0 && debugOnly.length > 0) throw new E2eError(`refused: ${debugOnly.join(', ')} not made for MODE=profile`, 2);
    chosen = chosen.filter((j) => j.profile);
  }
  const skipped = chosen.filter((j) => j.skip?.[platform]);
  const runnable = chosen.filter((j) => !j.skip?.[platform]);
  if (runnable.length === 0) throw new E2eError(`refused: nothing to run; ${skipped.map((j) => `${j.name} is skipped here: ${j.skip[platform]}`).join('; ')}`, 2);
  return { run: runnable, skipped };
}

const sleep = (ms, signal) =>
  new Promise((resolve, reject) => {
    if (signal.aborted) return reject(new Interrupted());
    const stop = () => (clearTimeout(timer), reject(new Interrupted()));
    const timer = setTimeout(() => (signal.removeEventListener('abort', stop), resolve()), ms);
    signal.addEventListener('abort', stop, { once: true });
  });

/**
 * Runs one journey; answers { passed, why, report }: `report` are lines the journey wants shown. Its log, pictures and
 * system log go to the folder `out`. `during(name)` runs at every look at the journey.
 */
async function runJourney(target, { name, minutes }, out, during) {
  const started = Date.now();
  const limit = Number(env.E2E_LIMIT_MS ?? minutes * 60_000);
  await target.stop();
  await target.start(name);
  let pid = null;
  let gone = 0;
  let result = null;
  let why = '';
  while (result === null) {
    const text = await target.read(`${name}.json`);
    try {
      result = text && JSON.parse(text.toString('utf8'));
    } catch {
      result = null;
    }
    if (result) break;
    await during?.(name);
    const now = await target.pid();
    pid = now ?? pid;
    gone = now ? 0 : gone + 1;
    if (gone >= 3) why = 'the test copy stopped by itself (see its device log)';
    if (Date.now() - started > limit) why = `no result after ${Math.round(limit / 60_000)} minutes`;
    if (why) break;
    await sleep(POLL_MS, target.signal);
  }
  pid ??= await target.pid();
  const save = async (file) => {
    const bytes = await target.read(file);
    if (bytes) writeFileSync(join(out, file), bytes);
  };
  await save(`${name}.log`);
  for (const picture of result?.pictures ?? []) {
    if (typeof picture === 'string' && picture.startsWith(`${name}-`) && /^[a-z0-9-]+\.png$/.test(picture)) await save(picture);
  }
  if (pid) writeFileSync(join(out, `${name}.device.log`), await target.log(pid));
  await target.stop();
  const passed = result?.passed === true;
  const report = Array.isArray(result?.report) ? result.report.filter((line) => typeof line === 'string') : [];
  return { passed, why: passed ? '' : why || String(result?.summary ?? 'failed'), report };
}

/**
 * Runs the journeys one after the other with one result line each; answers how many failed. `around`, for a journey's
 * surroundings: `before(name, index)`, `during(name)` and `after(name)`, which runs whatever happened. An E2eError from
 * any of them fails that journey, and the next one still runs.
 */
export async function runJourneys(target, { run: journeys, skipped }, platform, out, around = {}) {
  let failed = 0;
  for (const journey of skipped) say(`SKIP ${journey.name}: ${journey.skip[platform]}`);
  for (const [index, journey] of journeys.entries()) {
    const started = Date.now();
    let outcome;
    try {
      try {
        await around.before?.(journey.name, index);
        outcome = await runJourney(target, journey, out, around.during);
      } finally {
        await around.after?.(journey.name);
      }
    } catch (e) {
      if (e instanceof Interrupted || !(e instanceof E2eError)) throw e;
      outcome = { passed: false, why: outcome && !outcome.passed ? `${outcome.why}; ${e.message}` : e.message };
    }
    const seconds = Math.round((Date.now() - started) / 1000);
    if (!outcome.passed) failed++;
    say(outcome.passed ? `PASS ${journey.name} (${seconds} s)` : `FAIL ${journey.name} (${seconds} s): ${target.redact(outcome.why).replace(/\s*\n\s*/g, ' ')}`);
    for (const line of outcome.report ?? []) say(`  ${journey.name}: ${target.redact(line).replace(/\s*\n\s*/g, ' ')}`);
  }
  return failed;
}

/**
 * The end of a run, after the clean-up: its problems, where the logs are, what stopped it (`failure`), how many
 * journeys failed, and otherwise the summary line. Throws or sets the exit status when it was not a good run.
 */
export function conclude({ chosen, failed, failure, problems, logs }) {
  for (const p of problems) console.error(`FAIL: ${p}`);
  say(`logs and pictures: ${logs}`);
  if (failure) throw failure;
  const { run: journeys, skipped } = chosen;
  if (failed > 0) throw new E2eError(`${failed} of ${journeys.length} journeys failed`);
  if (problems.length > 0) process.exitCode = 1;
  else say(`all ${journeys.length} journeys passed${skipped.length > 0 ? `, ${skipped.length} skipped` : ''}`);
}

/** Runs `main(signal)` as the command `name`: Ctrl-C aborts the signal, errors become a line and the exit status. */
export async function command(name, main) {
  const controller = new AbortController();
  for (const s of ['SIGINT', 'SIGTERM', 'SIGHUP']) {
    process.on(s, () => {
      if (!controller.signal.aborted) console.error('interrupted: cleaning up, please wait');
      controller.abort();
    });
  }
  try {
    await main(controller.signal);
  } catch (e) {
    console.error(e instanceof E2eError ? `${name}: ${e.message}` : e);
    process.exitCode = e instanceof E2eError ? e.code : 1;
  }
}
