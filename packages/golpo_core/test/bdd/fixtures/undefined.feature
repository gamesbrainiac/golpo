Feature: Fixture undefined

  Scenario: Undefined step
    Given a counter at 1
    When something nobody implemented happens with "quoted" and 42
    Then the counter is 1
