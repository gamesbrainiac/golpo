@bdd-traceability @tooling
Feature: Shared step vocabulary
  Step definitions live in one shared library per layer and duplicates are
  rejected.

  Scenario: Ambiguous step
    Given two step definitions match the same step text
    When "make bdd" runs
    Then "make bdd" fails
    And the output names both step definitions
