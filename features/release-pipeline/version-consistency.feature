@release-pipeline @tooling
Feature: Version consistency
  Mirrors the requirement "Version consistency" of the release-pipeline spec.

  Scenario: Tag and pubspec agree
    When the release run is started for tag `v1.4.0` and `pubspec.yaml` says 1.4.0
    Then the version check passes

  Scenario: Mismatch
    When the tag says 1.4.0 and `pubspec.yaml` says 1.3.9
    Then the release run fails with a message naming both values and builds nothing
