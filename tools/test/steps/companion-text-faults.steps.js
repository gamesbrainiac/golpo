import { When, Then } from '@cucumber/cucumber';
import assert from 'node:assert/strict';
import { hostJourney, JOURNEY_TIMEOUT_MS } from '../support/host-journey.js';

// Steps of features/companion-texts/faults_journey.feature (task TXT-503). The journey runs once on the host, with all
// its faults; each scenario reads the lines of its own. `make e2e-android` and `make e2e-ios` run it on a device.
const { run, saw } = hostJourney('test/e2e/companion_text_faults_journey_test.dart');

const SOUND = 'the sound went on';

function step(define, pattern, lines) {
  define(pattern, { timeout: JOURNEY_TIMEOUT_MS }, function () {
    const { passed, output } = run();
    assert.ok(passed, `the journey failed:\n${output.slice(-6000)}`);
    for (const [name, seen] of Object.entries(lines)) assert.equal(saw(name), seen);
  });
}

step(When, /^the process dies twice on the way to a companion text and the app launches again$/, {
  killed: 'half of the text is there, nothing linked',
  'killed again': 'the text is prepared, nothing linked',
});
step(Then, /^nothing is linked before the text is whole, every byte is fetched once and the audiobook ends with one text$/, {
  'killed end': `one text, every byte fetched once, ${SOUND}`,
});

step(When, /^the converted cache of the linked text is deleted, with the Text tab open and closed$/, {
  'cache deleted': 'the open text follows two chapters on',
});
step(Then, /^the text is made again from its stored file without a request and the link is as before$/, {
  'cache deleted end': `the same text and link, no request, ${SOUND}`,
});

step(When, /^the plugin is removed while its text downloads in place of a linked one$/, {
  'plugin removed': 'the download is cancelled, no half file',
});
step(Then, /^the download is cancelled without a half file and the linked text is as before$/, {
  'plugin removed end': `the text from before is linked and opens, ${SOUND}`,
});

step(When, /^the text that should replace a linked one arrives damaged, then cut short, and then as a web page$/, {
  'damaged file': 'refused, the text from before is linked and opens meanwhile',
  'cut short file': 'refused, the text from before is linked',
  'web page': 'refused, the text from before is linked',
});
step(Then, /^all three are refused and the linked text is as before$/, { 'corrupt file end': SOUND });

step(When, /^the listener pauses the audiobook while its sound is measured$/, {});
step(Then, /^the measuring reports the interruption$/, {
  'measured sound': 'a pause is seen, a gap would NOT be seen here',
});
