@quality-gates @tooling
Feature: Coverage threshold
  Mirrors the requirement "Coverage threshold" of the quality-gates spec.

  Scenario: Coverage drop
    When a change reduces `golpo_core` coverage to 80%
    Then the coverage check fails and reports the package, its coverage and the threshold
