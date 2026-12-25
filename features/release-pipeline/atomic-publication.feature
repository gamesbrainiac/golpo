@release-pipeline @tooling
Feature: Atomic publication
  Mirrors the requirement "Atomic publication" of the release-pipeline spec.

  @wip @OPN-414
  Scenario: Complete publication
    When every step succeeds
    Then the release is public with all assets and the source lists the new version

  @wip @OPN-414
  Scenario: Upload fails midway
    When one asset upload fails
    Then the draft is deleted and neither release nor source changes

  @wip @OPN-414
  Scenario: Source update fails
    When the source commit fails after the release is published
    Then the release is returned to draft and the source is left unchanged
