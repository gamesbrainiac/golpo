@release-pipeline @tooling
Feature: Manual publish step
  Mirrors the requirement "Manual publish step" of the release-pipeline spec.

  Scenario: Release run ends before publishing
    When the builds and checks succeed
    Then the release run ends with a plan summary and publishes nothing

  Scenario: Owner does not publish
    When the owner never starts the publish run
    Then nothing is published

  @wip @OPN-409
  Scenario: Other actor refused
    When an account other than the owner's starts the publish run
    Then the run fails before reading any secret

  Scenario: Plan summary
    When the release run finishes
    Then the summary lists version, asset names, hashes of the unsigned build outputs and the approved release notes, and says the final checksums are computed after signing
