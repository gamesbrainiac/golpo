// `make e2e-ios`: the journeys of `make e2e-android` on an iOS simulator of this Mac (add-plugin-runtime task 7.2;
// docs/device-tests.md). The run makes a simulator of its own and deletes it at the end, also after a failure or
// Ctrl-C; the simulators you made are never used, started, stopped, erased or deleted.
//
//   ONLY=a,b          only these journeys (tools/e2e-android/journeys.mjs)
//   SPEECH_DATA=1     the journey `listening` may download Apple's language data into the simulator of this run
//   KEEP=1            leave the simulator running with the test copy in it (make e2e-ios-clean removes it)
//   --clean           only remove simulators that ended runs left behind
//
// It runs on a developer's Mac only, never on a CI service. Exit status: 0 every journey that can run here passed,
// 1 something failed, 2 refused, 130 interrupted. A journey that cannot run on a simulator is printed as SKIP with
// the reason.
//
// The part it shares with `make e2e-android` is tools/e2e-android/runner.mjs. For the tests: E2E_BUILD (a program in
// place of build.sh), E2E_SAY (speech.mjs), E2E_APP, E2E_OUT, E2E_HOST, E2E_POLL_MS, E2E_LIMIT_MS.
import { existsSync, mkdirSync, readFileSync, rmSync } from 'node:fs';
import { join } from 'node:path';
import { repoRoot, writeFixtures } from '../e2e-android/fixtures.mjs';
import { chooseJourneys, command, conclude, E2eError, refuseOnCi, run, runJourneys, say } from '../e2e-android/runner.mjs';
import { requireTestApp, Simulator, TEST_ID } from './simctl.mjs';
import { makeSpeech } from './speech.mjs';

const env = process.env;
const OUT = env.E2E_OUT ?? join(repoRoot, 'build/e2e-ios');
const APP = env.E2E_APP ?? join(OUT, 'Runner.app');
const HOST = env.E2E_HOST ?? process.platform;
const MINIMUM = /^IOS_MIN_VERSION=(.+)$/m.exec(readFileSync(join(repoRoot, 'tools/versions.env'), 'utf8'))[1];

async function main(signal) {
  refuseOnCi();
  if (HOST !== 'darwin') throw new E2eError(`refused: an iOS simulator needs a Mac with Xcode, and this host is ${HOST}; on this machine use make e2e-android`, 2);
  if (env.MODE && env.MODE !== 'debug') throw new E2eError(`refused: a simulator runs debug builds only, not MODE=${env.MODE}; the journeys that measure run with make e2e-android`, 2);
  const simulator = new Simulator({ signal });
  if (process.argv.includes('--clean')) return void (await simulator.clean());
  const chosen = chooseJourneys('ios');
  const listening = chosen.run.find((j) => j.name === 'listening');
  if (env.SPEECH_DATA && env.SPEECH_DATA !== '1') throw new E2eError(`refused: SPEECH_DATA=1 or nothing, not SPEECH_DATA=${env.SPEECH_DATA}`, 2);
  if (env.SPEECH_DATA && !listening) throw new E2eError('refused: SPEECH_DATA=1 is for the journey listening, which this run leaves out', 2);
  // Loading may take five minutes more.
  if (env.SPEECH_DATA) chosen.run = chosen.run.map((j) => (j === listening ? { ...j, minutes: j.minutes + 6 } : j));
  const model = await simulator.model(MINIMUM);
  for (const name of await simulator.left()) say(`note: the simulator "${name}" of an earlier run is still there; make e2e-ios-clean removes it`);

  rmSync(OUT, { recursive: true, force: true });
  mkdirSync(OUT, { recursive: true });
  const speech = listening ? await makeSpeech(join(OUT, 'speech'), signal) : {};
  const fixtures = writeFixtures(join(OUT, 'fixtures.json'), speech);
  say('building the test copy (debug, iOS simulator)');
  const built = await run(env.E2E_BUILD ?? join(repoRoot, 'tools/e2e-ios/build.sh'), [], { signal, inherit: true, env: { ...env, E2E_APP: APP } });
  if (built.status !== 0 || !existsSync(APP)) throw new E2eError('the test copy could not be built (see above)');
  await requireTestApp(APP, signal);
  say(`the app is ${TEST_ID} ("Golpo test")`);

  let failure = null;
  let failed = 0;
  try {
    say(`made the simulator "${await simulator.create(model)}" (${model.label}); starting it, which takes a minute or two`);
    await simulator.boot();
    await simulator.install(APP, fixtures);
    failed = await runJourneys(simulator, chosen, 'ios', OUT);
  } catch (e) {
    failure = e;
  }

  // From here on nothing is interrupted: a second Ctrl-C does not stop the clean-up.
  const problems = [];
  if (env.KEEP === '1' && simulator.made) {
    say('KEEP=1: the simulator stays, with "Golpo test" in it; open -a Simulator shows it, make e2e-ios-clean removes it');
  } else {
    try {
      const name = await simulator.remove();
      if (name) say(`removed the simulator "${name}"`);
    } catch (e) {
      problems.push(`the simulator of this run may still be there (${e.message}); run make e2e-ios-clean`);
    }
  }
  conclude({ chosen, failed, failure, problems, logs: env.E2E_OUT ? OUT : 'build/e2e-ios/' });
}

await command('e2e-ios', main);
