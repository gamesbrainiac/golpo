import { When, Then } from '@cucumber/cucumber';
import { spawnSync } from 'node:child_process';
import { chmodSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import assert from 'node:assert/strict';
import { hostJourney, JOURNEY_TIMEOUT_MS } from '../support/host-journey.js';
import { repoRoot } from '../support/mock-store.js';

// The @e2e journey scenarios of the mock store plugin (task REF-601). The happy path and the faults run the journeys of
// `make e2e-android TARGET=emulator` on the host; the health check runs that command itself against a pretend adb.
const journeyOf = (name) => hostJourney(`test/e2e/mock_store_${name}journey_test.dart`, ['GOLPO_DEV_HOSTS=true']);
const journey = journeyOf('');
const corruptFile = journeyOf('corrupt_file_');
const noCredits = journeyOf('no_credits_');

const passes = (which) => {
  const { passed, output } = which.run();
  assert.ok(passed, `the journey failed:\n${output.slice(-6000)}`);
};

When(/^the job runs the journey with the seeded user$/, { timeout: JOURNEY_TIMEOUT_MS }, function () {
  passes(journey);
});

Then(/^the credit balance drops by 1, the decrypted book appears in the library with its chapters and playback starts$/, function () {
  assert.equal(journey.saw('asked'), 'the consent screen for the link, with both warnings');
  assert.equal(journey.saw('signed in'), 'past the warning, 3 credits');
  assert.equal(journey.saw('library'), '"Dracula" once, decrypted, with 4 chapters');
  assert.equal(journey.saw('playing'), 'one second of "Dracula"');
  assert.equal(journey.saw('balance'), '2 credits');
});

When(/^the corrupt-file fault is enabled before the download$/, { timeout: JOURNEY_TIMEOUT_MS }, function () {
  passes(corruptFile);
});

Then(/^the download is rejected on digest mismatch, no book is added to the library and the user sees a retry option$/, function () {
  assert.equal(corruptFile.saw('damaged'), 'refused by its digest, no book, "Retry" is offered');
  assert.equal(corruptFile.saw('end'), 'one book, 2 credits left');
});

When(/^the seeded user with no credits taps Get on a credit title$/, { timeout: JOURNEY_TIMEOUT_MS }, function () {
  passes(noCredits);
});

Then(/^the app offers an explanation and no title is added$/, function () {
  assert.equal(noCredits.saw('no credits'), '"You have 0 credits", nothing to tap, no title added');
});

When(/^the mock store fails its health check$/, { timeout: 180_000 }, function () {
  // The store's own script, with a seed folder that does not exist: the service says so in its log and ends.
  const dir = mkdtempSync(join(tmpdir(), 'golpo-unhealthy-store-'));
  try {
    const sdk = join(dir, 'sdk');
    mkdirSync(join(sdk, 'platform-tools'), { recursive: true });
    mkdirSync(join(sdk, 'build-tools/36.0.0'), { recursive: true });
    const program = (path, text) => (writeFileSync(path, text), chmodSync(path, 0o755));
    program(join(sdk, 'platform-tools/adb'), `#!/bin/sh\nexec "${process.execPath}" "${join(repoRoot, 'tools/e2e-android/test/fake-adb.mjs')}" "$@"\n`);
    program(join(sdk, 'build-tools/36.0.0/aapt2'), '#!/bin/sh\nexit 1\n');
    program(join(dir, 'build.sh'), '#!/bin/sh\necho "the test copy is built"\n');
    writeFileSync(join(dir, 'calls'), '');
    const env = { ...process.env };
    for (const key of ['CI', 'DEVICE', 'ONLY', 'KEEP', 'MODE', 'SPEECH_DATA', 'MOCK_STORE_WAIT_SECONDS']) delete env[key];
    const r = spawnSync(process.execPath, [join(repoRoot, 'tools/e2e-android/run.mjs')], {
      encoding: 'utf8',
      timeout: 170_000,
      env: {
        ...env,
        TARGET: 'emulator',
        ANDROID_HOME: sdk,
        E2E_BUILD: join(dir, 'build.sh'),
        E2E_OUT: join(dir, 'out'),
        E2E_STORE_PORT: '18443',
        MOCK_STORE_RUN_DIR: dir,
        MOCK_STORE_SKIP_PLUGIN: '1',
        MOCK_STORE_SEED_DIR: join(dir, 'no-such-seed'),
        FAKE_STATE: dir,
        FAKE: JSON.stringify({ devices: 'emulator-5554\tdevice\n', props: { 'ro.boot.qemu': '1' } }),
      },
    });
    this.unhealthy = {
      status: r.status,
      output: `${r.stdout}${r.stderr}`,
      calls: readFileSync(join(dir, 'calls'), 'utf8'),
      log: readFileSync(join(dir, 'out/store-service.log'), 'utf8'),
    };
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

Then(/^the job fails with the service log attached and does not run the journey$/, function () {
  const { status, output, calls, log } = this.unhealthy;
  assert.equal(status, 1, output);
  assert.match(log, /no-such-seed/, 'the log says why the store is not healthy');
  assert.ok(output.includes(log.trim()), `the log is shown:\n${output}`);
  assert.match(output, /the mock store is not healthy .*no journey was run/);
  assert.doesNotMatch(output, /the test copy is built|^(PASS|FAIL) mock-store/m);
  assert.doesNotMatch(calls, /"install"|am start/);
});
