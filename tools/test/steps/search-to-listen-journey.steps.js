import { When, Then } from '@cucumber/cucumber';
import assert from 'node:assert/strict';
import { hostJourney, JOURNEY_TIMEOUT_MS } from '../support/host-journey.js';

// Steps of features/search-to-listen/device_journey.feature (task SRD-402). The first one runs the real journey on the
// host; the second reads what it saw. `make e2e-android` and `make e2e-ios` run the same file on a device.
const { run, saw } = hostJourney('test/e2e/search_download_play_journey_test.dart');

When(/^the host runs the journey with a fake credit plugin and the fake range server$/, { timeout: JOURNEY_TIMEOUT_MS }, function () {
  const { passed, output } = run();
  assert.ok(passed, `the journey failed:\n${output.slice(-6000)}`);
});

Then(/^the journey passes with the book found, confirmed, downloaded, played while downloading and in the library$/, function () {
  assert.equal(saw('found'), '"Persuasion" for 1 credit');
  assert.equal(saw('details'), '"Use 1 credit" after signing in, 3 credits left');
  assert.equal(saw('cancelled'), 'no acquire call, 3 credits left');
  assert.equal(saw('confirmed'), 'one acquire call, 2 credits left');
  assert.equal(saw('listening'), 'the first file plays, no book in the library yet');
  assert.equal(saw('finished'), 'playback went on from the library copy');
  assert.equal(saw('library'), '"Persuasion" once, one acquire call, 2 credits left');
});

// On devices: run by hand on the developer's Mac, never by these steps (@owner-run).
const pending = (what) => {
  throw new Error(`pending (owner-run): ${what} (docs/device-tests.md)`);
};

When(/^the owner runs the journey on the connected Android tablet$/, function () {
  pending('ONLY=search-download-play make e2e-android');
});

When(/^the journey runs on an iOS simulator$/, function () {
  pending('ONLY=search-download-play make e2e-ios');
});

Then(/^the run prints its passing result line$/, function () {
  pending('the command prints "PASS search-download-play"');
});
