@quality-gates @tooling
Feature: CI runs the same gates
  Mirrors the requirement "CI runs the same gates" of the quality-gates spec.

  @wip @FND-701
  Scenario: Push with an analysis warning
    When a push to main introduces a static analysis warning
    Then the hosted run fails and the warning is shown in the job summary

  @wip @FND-701
  Scenario: Hooks bypassed locally
    When a commit made with hooks disabled is pushed to main
    Then the hosted run applies the same format, analysis and traceability checks and fails if they fail
