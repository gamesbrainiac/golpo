@release-pipeline @tooling
Feature: Dry run
  Mirrors the requirement "Dry run" of the release-pipeline spec.

  Scenario: Dry run publishes nothing
    When a dry run completes
    Then the releases repository is unchanged and the summary lists the planned assets
