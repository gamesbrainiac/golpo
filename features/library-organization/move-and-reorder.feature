@library-organization @domain
Feature: Move and reorder items
  Books and folders move between folders and reorder manually.

  @wip @LIB-304
  Scenario: Move into a folder
    Given the current level has the book "Dune" and a folder "Sci-fi"
    When the user moves the book "Dune" into the folder "Sci-fi"
    Then the current level no longer lists the book "Dune"
    And the folder "Sci-fi" contains the book "Dune"

  @wip @LIB-304
  Scenario: Prevent a cycle
    Given the folder "Sci-fi" contains a folder "Classics"
    When the user moves the folder "Sci-fi" into the folder "Classics"
    Then the move is refused with a message

  @wip @LIB-304
  Scenario: Manual reorder
    Given the sort is set to manual
    And the current level lists the books "Dune" and "Emma" in that order
    When the user drags the book "Emma" above the book "Dune"
    Then the order is "Emma" then "Dune"
    And the order is the same after the library is reopened
