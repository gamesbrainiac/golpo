@open-distribution-ios @tooling
Feature: AltStore source published from the releases repository
  Mirrors the requirement "AltStore source published from the releases repository" of the open-distribution-ios spec.

  @wip @OPN-312
  Scenario: Source is reachable
    When the source address is requested after a release
    Then it returns valid JSON over HTTPS without authentication

  @wip @OPN-312
  Scenario: Release candidates are not listed
    When a pre-release (`-rc.n`) is published
    Then the source is unchanged and the IPA exists only as a GitHub release asset

  @wip @OPN-312
  Scenario: Update appears in AltStore
    When a new stable release is published
    Then the source lists the new version first with a download URL to its IPA
