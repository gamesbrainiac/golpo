import { When, Then } from '@cucumber/cucumber';
import assert from 'node:assert/strict';
import { JOURNEY_TIMEOUT_MS, companionJourney, saw } from '../support/companion-journey.js';

// Steps of features/companion-texts/journey.feature (task TXT-501). The first one runs the real journey on the host
// (../support/companion-journey.js); each of the others reads what the journey saw at its step.
const pending = (task, what) => {
  throw new Error(`pending (${task}): ${what}`);
};

When(/^the listener searches the Search tab for "dracula" in the companion text journey$/, { timeout: JOURNEY_TIMEOUT_MS }, function () {
  const { passed, output } = companionJourney();
  assert.ok(passed, `the journey failed:\n${output.slice(-6000)}`);
});

Then(/^the journey finds ebook (\d+) of Project Gutenberg marked "([^"]+)" without a request$/, function (ebook, badge) {
  assert.equal(saw('search'), `"dracula" finds ebook ${ebook}, ${badge}, without a request`);
});

Then(/^the journey offers the audiobook "([^"]+)" first of (\d+) audiobooks$/, function (title, count) {
  assert.equal(saw('choose'), `"${title}" is the first of ${count} audiobooks`);
});

Then(/^the journey downloads the EPUB once and links it to the audiobook$/, function () {
  assert.equal(saw('linked'), 'epub, ebook 345, one file');
});

Then(/^the journey's book shows "([^"]+)"$/, function (summary) {
  assert.equal(saw('matched'), summary);
});

/** "CHAPTER X" in a step: the audio chapter, its state, the heading and the marked paragraph the journey saw. */
function at(step, { audio, state, chapter }) {
  const line = saw(step);
  if (audio) assert.ok(line.startsWith(`audio chapter ${audio} (${state}), `), line);
  assert.ok(line.includes(`text "${chapter} `), line);
}

Then(/^Read shows text chapter "([^"]+)" in the journey while the audio is paused$/, function (chapter) {
  at('reading', { audio: 1, state: 'paused', chapter });
});

Then(/^the journey's text follows the audio into "([^"]+)" while it plays$/, function (chapter) {
  at('followed', { audio: 2, state: 'playing', chapter });
});

Then(/^choosing "([^"]+)" in the journey's contents leaves the audio before chapter (\d+)$/, function (chapter, before) {
  at('browsing', { chapter });
  assert.ok(Number(/^audio chapter (\d+) /.exec(saw('browsing'))[1]) < Number(before), saw('browsing'));
});

Then(/^"Listen from this chapter" moves the journey's audio to chapter (\d+) and it keeps playing$/, function (chapter) {
  at('listening', { audio: chapter, state: 'playing', chapter: 'CHAPTER X' });
});

Then(/^the journey's text follows the audio again into "([^"]+)"$/, function (chapter) {
  at('followed again', { audio: 11, state: 'playing', chapter });
});

// On devices: run by the owner (`ONLY=companion-text make e2e-android`), never by these steps.
When(/^the owner runs the companion text journey on an attached Android device$/, function () {
  pending('owner-run', 'ONLY=companion-text make e2e-android on the developer\'s Mac (docs/device-tests.md)');
});

Then(/^the device journey passes with the sound played at volume zero$/, function () {
  pending('owner-run', 'the command prints "PASS companion-text"');
});

When(/^the companion text journey runs on the iOS simulator$/, function () {
  pending('TXT-502', 'run app/integration_test/companion_text_journey_test.dart with make e2e-ios');
});

Then(/^the simulator journey passes$/, function () {
  pending('TXT-502', 'assert the passing result line of make e2e-ios');
});
