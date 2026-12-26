import { When, Then } from '@cucumber/cucumber';
import assert from 'node:assert/strict';
import { hostJourney, JOURNEY_TIMEOUT_MS } from '../support/host-journey.js';

// Steps of features/plugin-management/plugin_journey.feature (task PLG-702). The first one runs the real journey on the
// host; the others read what it saw. `make e2e-android` and `make e2e-ios` run the same file on a device.
const { run, saw } = hostJourney('test/e2e/plugin_journey_test.dart');

When(/^the integration test installs the conformance fixture plugin from a file and accepts the consent screen$/, { timeout: JOURNEY_TIMEOUT_MS }, function () {
  const { passed, output } = run();
  assert.ok(passed, `the journey failed:\n${output.slice(-6000)}`);
  assert.equal(saw('asked'), 'the consent screen, with both warnings');
  assert.equal(saw('installed'), '1.0.0 from a file, after the consent screen');
});

When(/^the test enables the plugin and runs a gateway search that the plugin answers$/, function () {
  assert.equal(saw('searched'), '"Answer to qxfirst" from version 1.0.0');
});

When(/^the test disables the plugin, installs the fixture update that asks for a new permission and approves the permission diff$/, function () {
  assert.equal(saw('disabled'), 'no result and no request');
  assert.equal(saw('updated'), '1.1.0 only after "New: can contact covers.example.org" was approved');
});

When(/^the test removes the plugin$/, function () {
  assert.match(saw('removed'), /^nothing left in /);
});

Then(/^the search showed the plugin's results, the update applied only after approval, and the removal left no plugin data behind$/, function () {
  assert.equal(saw('searched again'), '"Answer to qxthird" from version 1.1.0');
  for (const place of ['files', 'secure store', 'table plugin_installs', 'table plugin_kv', 'table plugin_logs']) assert.ok(saw('removed').includes(place), place);
});
