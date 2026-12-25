@release-pipeline @tooling
Feature: Dry run
  Mirrors the requirement "Dry run" of the release-pipeline spec.

  @wip @OPN-414
  Scenario: Dry run publishes nothing
    When a dry run completes
    Then the releases repository is unchanged and the summary lists the planned assets
