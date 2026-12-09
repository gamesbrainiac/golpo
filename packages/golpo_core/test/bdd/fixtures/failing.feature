Feature: Fixture failing

  Scenario: Failing assertion
    Given a counter at 1
    Then the counter is 5
    And the counter is 1
