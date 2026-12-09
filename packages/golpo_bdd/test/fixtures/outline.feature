Feature: Fixture outline

  Scenario Outline: Adding <a> and <b>
    Given a counter at <a>
    When I add <b>
    Then the counter is <sum>

    Examples:
      | a | b | sum |
      | 1 | 2 | 3   |
      | 5 | 5 | 10  |
