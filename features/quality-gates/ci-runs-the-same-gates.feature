@quality-gates @tooling
Feature: CI runs the same gates
  Mirrors the requirement "CI runs the same gates" of the quality-gates spec.

  @wip @FND-701
  Scenario: Pull request with analysis warning
    When a pull request introduces a static analysis warning
    Then the pipeline fails and the warning is shown in the job summary

  @wip @FND-701
  Scenario: Hooks bypassed locally
    When a commit made with hooks disabled is pushed in a pull request
    Then the pipeline applies the same checks and fails if they fail
