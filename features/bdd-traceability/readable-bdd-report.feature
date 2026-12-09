@bdd-traceability @tooling
Feature: Readable BDD report
  make bdd produces a machine-readable result file and a readable summary.

  Scenario: Report after a failure
    Given one scenario fails
    When "make bdd" runs
    Then the summary shows the feature, the scenario, the failing step and the assertion message
    And the result file is written to the documented path
