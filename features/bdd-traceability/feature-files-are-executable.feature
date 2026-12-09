@bdd-traceability @tooling
Feature: Feature files are the executable specification
  Behaviour is described in Gherkin feature files under features/<capability>/
  and every scenario runs as an automated test through make bdd.

  Scenario: Running a feature
    Given a feature file with one passing scenario
    When "make bdd" runs
    Then the scenario is executed and reported by name as passed

  Scenario: Undefined step
    Given a feature scenario that uses a step with no step definition
    When "make bdd" runs
    Then "make bdd" fails
    And the output names the feature file, the scenario and the undefined step
