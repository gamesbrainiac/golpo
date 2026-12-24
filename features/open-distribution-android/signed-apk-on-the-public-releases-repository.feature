@open-distribution-android @tooling
Feature: Signed APK on the public releases repository
  Release APKs sit on the public releases repository; the private code repository hosts no binary.

  @wip @OPN-214
  Scenario: Release appears publicly
    When a release is published
    Then its APK assets can be downloaded without signing in to GitHub

  @wip @OPN-214
  Scenario: No binaries in the code repository
    When the release workflow completes
    Then no APK is attached to any release of the private code repository
