@release-pipeline @tooling
Feature: Rollback by withdrawal
  Mirrors the requirement "Rollback by withdrawal" of the release-pipeline spec.

  Scenario: Withdraw a release
    When the owner withdraws version 1.4.0
    Then the repository's latest release is 1.3.2 and the source's newest entry is 1.3.2

  Scenario: Withdraw the only release
    When the owner withdraws the only published release
    Then the repository has no latest release, the source lists no versions and the app announces nothing

  Scenario: Withdraw is idempotent
    When withdrawal runs twice
    Then the second run changes nothing and reports success

  Scenario: Update check after withdrawal
    When the app checks after withdrawal
    Then it does not announce version 1.4.0
