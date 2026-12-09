@bdd-traceability @tooling
Feature: Spec to feature traceability
  The traceability check compares spec scenarios with feature scenarios by
  normalised name.

  Scenario: Missing feature scenario
    Given a spec for capability "app-shell" has a scenario "Switching tabs"
    And no feature scenario named "Switching tabs" exists under "features/app-shell/"
    When the traceability check runs
    Then the check exits non-zero
    And the check reports "app-shell: Switching tabs"

  Scenario: Everything covered
    Given every spec scenario has a matching feature scenario
    When the traceability check runs
    Then the check exits zero
    And the check prints the covered count per capability

  @wip @FND-208
  Scenario: Capability not yet enforced
    Given a capability of an active change is not listed as in progress
    And that capability has no feature files
    When the traceability check runs
    Then the check does not report its scenarios as missing

  Scenario: Orphan feature scenario
    Given a feature scenario has no matching spec scenario
    And the feature scenario is not tagged "@extra"
    When the traceability check runs
    Then the check reports the feature scenario as a warning
    And the check exits zero
