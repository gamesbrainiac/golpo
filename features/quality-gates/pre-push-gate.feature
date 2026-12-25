@quality-gates @tooling
Feature: Pre-push gate
  Mirrors the requirement "Pre-push gate" of the quality-gates spec.

  @wip @FND-505
  Scenario: Failing test on push
    When a contributor pushes a branch with a failing unit test
    Then the push is blocked and the failing test is named
