@quality-gates @tooling
Feature: Guardrail files are flagged
  Mirrors the requirement "Guardrail files are flagged" of the quality-gates spec.

  @wip @FND-707
  Scenario: Agent lowers a threshold
    When a commit to be pushed changes a coverage threshold
    Then the push report names the file and fails until it is run with the owner's acknowledgement

  Scenario: Skipped or deleted tests
    When a change deletes a test file or adds a skip marker without the `@wip` convention
    Then the check fails and lists the affected tests
