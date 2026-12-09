@library-organization @widget
Feature: Edit title validation
  An empty title cannot be saved.

  @wip @LIB-311
  Scenario: Empty title rejected
    Given the library has the book "Dune"
    When the user saves an empty title for "Dune"
    Then the save is refused
    And the title field shows an error
