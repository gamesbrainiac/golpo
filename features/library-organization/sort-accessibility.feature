@library-organization @widget
Feature: Sort control accessibility
  The sort control announces the current sort and is easy to hit.

  @wip @LIB-307
  Scenario: Sort control accessibility
    Given the library has the book "Dune"
    And the sort is "title"
    When a screen reader focuses the sort control
    Then the screen reader announces the current sort "title"
    And the sort control is at least 44 points high and wide
