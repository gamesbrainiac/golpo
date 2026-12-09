@bdd-traceability @tooling
Feature: Red before green
  Implementation of a task group requires its feature scenarios to exist first.

  @wip @FND-208
  Scenario: Implementation without features
    Given an implementation task is submitted for a capability that has no feature files
    When the traceability check runs
    Then the check fails
    And the task cannot pass "make check"
