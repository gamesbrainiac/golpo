import { When, Then } from '@cucumber/cucumber';
import assert from 'node:assert/strict';
import { hostJourney, JOURNEY_TIMEOUT_MS } from '../support/host-journey.js';

// Steps of features/search-to-listen/faults_journey.feature (task SRD-403). The journey runs once on the host, with all
// its faults; each scenario reads the two lines of its own. `make e2e-android` and `make e2e-ios` run it on a device.
const { run, saw } = hostJourney('test/e2e/download_faults_journey_test.dart');

const ENDED = 'one book, 2 credits left';

function fault(pattern, name, seen) {
  When(pattern, { timeout: JOURNEY_TIMEOUT_MS }, function () {
    const { passed, output } = run();
    assert.ok(passed, `the journey failed:\n${output.slice(-6000)}`);
    assert.equal(saw(name), seen);
  });
}

function ends(pattern, name) {
  Then(pattern, function () {
    assert.equal(saw(`${name} end`), ENDED);
  });
}

fault(
  /^the process dies while the title downloads and the app launches again$/,
  'killed',
  'half way through file 2, then at the hand-over',
);
ends(/^the download goes on from its part file and the library ends with one book for the title$/, 'killed');

fault(/^a link of the title expires while it downloads$/, 'expired link', 'refused once, asked for new links once');
ends(
  /^the descriptor is refreshed, the download goes on and the library ends with one book for the title$/,
  'expired link',
);

fault(
  /^Wi-Fi is lost while the title downloads and comes back$/,
  'no Wi-Fi',
  'waiting, nothing fetched over cellular',
);
ends(/^the entry waits and then goes on by itself and the library ends with one book for the title$/, 'no Wi-Fi');

fault(
  /^the device runs out of space while the title downloads$/,
  'full disk',
  'waiting for storage, nothing in the library',
);
ends(
  /^the entry waits for storage, nothing is added to the library until it finishes and no credit is spent again$/,
  'full disk',
);

fault(
  /^the plugin's sign-in has expired when a link must be refreshed$/,
  'signed out',
  'the download offers "Sign in"',
);
// Twice: while the app runs, and while it is not running.
Then(
  /^the entry shows the sign-in fix and goes on after sign-in, with no second spend and one library book for the title$/,
  function () {
    assert.equal(saw('signed out end'), ENDED);
    assert.equal(saw('signed out while dead'), 'the download offers "Sign in"');
    assert.equal(saw('signed out while dead end'), ENDED);
  },
);
