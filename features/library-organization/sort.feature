@library-organization @domain
Feature: Sort the library
  Items sort by title, author, recently played, recently added or manual order, and the choice is remembered.

  @wip @LIB-307
  Scenario: Sort by author
    Given the current level has the book "Zeta" by "Ann", the book "Alpha" by "Ann" and the book "Beta" by "Bob"
    When the user picks the sort "author"
    Then the items are ordered "Alpha", "Zeta", "Beta"

  @wip @LIB-307
  Scenario: Recently played
    Given the current level has the books "Old", "New" and "Unplayed"
    And the book "Old" was played before the book "New"
    When the user picks the sort "recently played"
    Then the items are ordered "New", "Old", "Unplayed"

  @wip @LIB-307
  Scenario: Sort persists
    Given the user picked the sort "author"
    When the app is restarted
    Then the sort "author" is applied
