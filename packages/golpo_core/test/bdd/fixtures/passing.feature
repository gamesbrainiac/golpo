# comment line
@domain
Feature: Fixture passing
  Free description text.

  Background:
    Given a counter at 1

  Scenario: Passing scenario
    When I add 2
    Then the counter is 3
