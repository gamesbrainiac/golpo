import { When, Then } from '@cucumber/cucumber';

// Stubs of the @e2e journey scenarios of the mock store and LibriVox plugins (task REF-601). Each fails
// when executed; the scenarios are deferred (@wip @REF-60x) and the implementing task replaces the stub
// (REF-602 the health-check stop, REF-604 the happy path, REF-605 the faults, REF-606 LibriVox).
const pending = (task, what) => {
  throw new Error(`pending (${task}): ${what}`);
};

When(/^the job runs the journey with the seeded user$/, function () {
  pending('REF-604', 'run the mock-store journey on the Android emulator with the seeded user');
});

Then(/^the credit balance drops by 1, the decrypted book appears in the library with its chapters and playback starts$/, function () {
  pending('REF-604', 'assert the balance fell by 1, the book is in the library with its chapters and playback started');
});

When(/^the corrupt-file fault is enabled before the download$/, function () {
  pending('REF-605', 'enable the corrupt-file fault through the admin interface, then download');
});

Then(/^the download is rejected on digest mismatch, no book is added to the library and the user sees a retry option$/, function () {
  pending('REF-605', 'assert the digest-mismatch rejection, an unchanged library and a visible retry option');
});

When(/^the seeded user with no credits taps Get on a credit title$/, function () {
  pending('REF-605', 'tap Get on a credit title as the seeded user with no credits');
});

Then(/^the app offers an explanation and no title is added$/, function () {
  pending('REF-605', 'assert the explanation is shown and the library is unchanged');
});

When(/^the mock store container fails its health check$/, function () {
  pending('REF-602', 'start the job with a container whose health check fails');
});

Then(/^the job fails with the container log attached and does not run the journey$/, function () {
  pending('REF-602', 'assert the job failed, uploaded the container log and skipped the journey steps');
});

When(/^the end-to-end job searches "dracula", opens a result, downloads it and opens it from the library$/, function () {
  pending('REF-606', 'run the LibriVox journey against the fixtures mode of the mock store');
});

Then(/^the book is listed with its chapters and playback starts, with the audio served from the fixture server$/, function () {
  pending('REF-606', 'assert the book, its chapters, playback and that the audio came from the fixture server');
});

// Plugin management journey (task PLG-701); the implementing task is PLG-702.
When(/^the integration test installs the conformance fixture plugin from a file and accepts the consent screen$/, function () {
  pending('PLG-702', 'install the conformance fixture plugin from a file and accept consent in the integration test');
});

When(/^the test enables the plugin and runs a gateway search that the plugin answers$/, function () {
  pending('PLG-702', 'enable the plugin and run a gateway search answered by the fixture plugin');
});

When(/^the test disables the plugin, installs the fixture update that asks for a new permission and approves the permission diff$/, function () {
  pending('PLG-702', 'disable the plugin, install the update with a new permission and approve the diff');
});

When(/^the test removes the plugin$/, function () {
  pending('PLG-702', 'remove the plugin through the app');
});

Then(/^the search showed the plugin's results, the update applied only after approval, and the removal left no plugin data behind$/, function () {
  pending('PLG-702', 'assert the search results, the approval-gated update and the data-free removal');
});
