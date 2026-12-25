@release-pipeline @tooling
Feature: Manual publish step
  Mirrors the requirement "Manual publish step" of the release-pipeline spec.

  @wip @OPN-414
  Scenario: Release run ends before publishing
    When the builds and checks succeed
    Then the release run ends with a plan summary and publishes nothing

  @wip @OPN-414
  Scenario: Owner does not publish
    When the owner never triggers the publish pipeline
    Then nothing is published

  @wip @OPN-414
  Scenario: Other actor refused
    When an actor other than the owner triggers the publish pipeline
    Then the run fails before reading any secret

  @wip @OPN-414
  Scenario: Plan summary
    When the release run finishes
    Then the summary lists version, asset names, hashes of the unsigned build outputs and the changelog, and says the final checksums are computed after signing
