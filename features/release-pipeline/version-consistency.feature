@release-pipeline @tooling
Feature: Version consistency
  Mirrors the requirement "Version consistency" of the release-pipeline spec.

  @wip @OPN-414
  Scenario: Tag and pubspec agree
    When tag `v1.4.0` is pushed and `pubspec.yaml` says 1.4.0
    Then the version check passes

  @wip @OPN-414
  Scenario: Mismatch
    When the tag says 1.4.0 and `pubspec.yaml` says 1.3.9
    Then the workflow fails with a message naming both values and builds nothing
