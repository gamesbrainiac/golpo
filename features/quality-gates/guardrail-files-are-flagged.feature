@quality-gates @tooling
Feature: Guardrail files are flagged
  Mirrors the requirement "Guardrail files are flagged" of the quality-gates spec.

  @wip @FND-707
  Scenario: Agent lowers a threshold
    When a pull request authored by an agent changes a coverage threshold
    Then the guardrail check fails until the owner account applies the `guardrail-ack` label

  @wip @FND-508
  Scenario: Skipped or deleted tests
    When a pull request deletes a test file or adds a skip marker without the `@wip` convention
    Then the pipeline fails and lists the affected tests
