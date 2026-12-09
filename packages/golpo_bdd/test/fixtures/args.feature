Feature: Fixture arguments

  Scenario: Table and doc string
    Given a counter at 1
    And the following items:
      | name  | qty |
      | apple | 3   |
      | pear  | 4   |
    And the note:
      """
      first line
        indented
      """
    Then the items total 7
    And the note has 2 lines
    And the name is "Ada" and the ratio is 0.5 and the word is bare
