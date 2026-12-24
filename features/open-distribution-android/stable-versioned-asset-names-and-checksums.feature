@open-distribution-android @tooling
Feature: Stable versioned asset names and checksums
  Assets follow one naming pattern and SHA256SUMS lists every one.

  @wip @OPN-214
  Scenario: Names follow the pattern
    When version 1.4.0 is released
    Then the universal APK is named `golpo-open-1.4.0-universal.apk`

  @wip @OPN-214
  Scenario: Checksum verifies
    When a user runs a checksum check of the downloaded APK against `SHA256SUMS`
    Then it matches

  @wip @OPN-214
  Scenario: Asset missing from the checksum file
    When an asset is attached that `SHA256SUMS` does not list
    Then the release check fails and nothing is published
