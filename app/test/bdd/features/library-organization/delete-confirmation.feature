# Generated copy of features/library-organization/delete-confirmation.feature - do not edit; run tools/bdd/sync-features.sh
@library-organization @widget
Feature: Delete confirmation
  Deleting asks for confirmation that states what will be removed.

  @wip
  Scenario: Delete a folder
    Given the library has a folder "Sci-fi" containing 3 books
    When the user chooses delete for the folder "Sci-fi"
    Then the confirmation states that 3 books are affected
    And nothing has been removed yet

  @wip
  Scenario: Cancel
    Given the library has the book "Dune"
    When the user chooses delete for "Dune" and dismisses the confirmation
    Then the row of "Dune" is still listed
