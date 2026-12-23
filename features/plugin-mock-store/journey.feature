@plugin-mock-store @tooling @e2e
Feature: Full journey against the mock store
  A CI job starts the mock store as plain Node (CI runs no podman) and runs the full journey on the
  iOS simulator (install by link, accept the unverified warnings, sign in, search, buy with a credit,
  download, decrypt, library, playback) and the fault scenarios. The Android emulator run is local
  only (`make e2e-android`) and is not part of the CircleCI pipeline.

  @wip @REF-604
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

  @wip @REF-602
  Scenario: Journey stops on a CI failure
    When the mock store fails its health check
    Then the job fails with the service log attached and does not run the journey
