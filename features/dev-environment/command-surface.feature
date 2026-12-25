@dev-environment @tooling
Feature: Single command surface
  Every routine developer action is a named make target, and `make check` runs every gate.

  Scenario: Listing targets
    When a contributor runs "make help" in a fresh clone
    Then every target named above is listed with a description

  Scenario: Check aggregates the gates
    When a contributor runs "make check"
    Then formatting, static analysis, unit tests, BDD tests and the traceability check all run
    And the command exits non-zero if any of them fails
