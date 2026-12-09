@bdd-traceability @tooling
Feature: Deferred scenarios are explicit
  A scenario that cannot yet run is tagged, skipped and listed so main stays
  green.

  Scenario: Work in progress scenario
    Given a scenario tagged "@wip @FND-203"
    When "make bdd" runs
    Then "make bdd" skips the scenario
    And the traceability report lists the scenario under deferred with the task id "FND-203"

  Scenario: Host-only scenario in the container
    Given a scenario tagged "@host"
    When "make bdd" runs with GOLPO_IN_CONTAINER=1
    Then "make bdd" skips the scenario
    And the scenario is reported as host-only

  Scenario: Owner-run scenario
    Given a scenario tagged "@owner-run"
    When "make bdd" runs
    Then "make bdd" skips the scenario
    And the report lists the scenario as owner-run
    And "make bdd" does not fail

  Scenario: Leftover wip after archive
    Given a capability's change is archived
    And one of its scenarios is still tagged "@wip"
    When the traceability check runs
    Then the check fails
