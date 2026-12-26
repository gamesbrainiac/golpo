import { When, Then } from '@cucumber/cucumber';

// Stubs of the @e2e journey scenarios of the mock store plugin (task REF-601). Each fails
// when executed; the scenarios are deferred (@wip @REF-60x) and the implementing task replaces the stub
// (REF-604 the happy path and the health-check stop, REF-605 the faults).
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

When(/^the mock store fails its health check$/, function () {
  pending('REF-604', 'start the job with a mock store whose health check fails');
});

Then(/^the job fails with the service log attached and does not run the journey$/, function () {
  pending('REF-604', 'assert the job failed, uploaded the service log and skipped the journey steps');
});
