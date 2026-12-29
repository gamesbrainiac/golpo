@plugin-mock-store @tooling @e2e
Feature: Full journey against the mock store
  The end-to-end run on the developer machine starts the mock store as plain Node and runs the full
  journey (install by link, accept the unverified warnings, sign in, search, buy with a credit,
  download, decrypt, library, playback) and the fault scenarios on an iOS simulator (`make e2e-ios`)
  and on an Android emulator (`make e2e-android TARGET=emulator`). No hosted service runs it.

  The scenarios without a tag for a later task run here on the host: the journey through
  app/test/e2e/mock_store_journey_test.dart against the real store as a process on loopback, with a
  fake audio player and a sign-in page without a web view; the health check through the command
  itself, with the store's own script and a pretend adb. On an emulator the lead runs them by hand
  (docs/device-tests.md).

  Scenario: Happy path
    When the job runs the journey with the seeded user
    Then the credit balance drops by 1, the decrypted book appears in the library with its chapters and playback starts

  @wip @REF-605
  Scenario: Corrupt file
    When the corrupt-file fault is enabled before the download
    Then the download is rejected on digest mismatch, no book is added to the library and the user sees a retry option

  @wip @REF-605
  Scenario: Insufficient credits in the app
    When the seeded user with no credits taps Get on a credit title
    Then the app offers an explanation and no title is added

  Scenario: Journey stops when the store is unhealthy
    When the mock store fails its health check
    Then the job fails with the service log attached and does not run the journey
