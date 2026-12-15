# Generated copy of features/library-organization/delete-confirmation.feature - do not edit; run tools/bdd/sync-features.sh
@library-organization @widget
Feature: Delete confirmation
  Deleting asks for confirmation that states what will be removed.

  Scenario: Delete a folder
    Given the library has a folder "Sci-fi" containing 3 books
    When the user chooses delete for the folder "Sci-fi"
    Then the confirmation states that 3 books are affected
    And nothing has been removed yet

  Scenario: Cancel
    Given the library has the book "Dune"
    When the user chooses delete for "Dune" and dismisses the confirmation
    Then the row of "Dune" is still listed

  @wip
  Scenario: Delete confirmation for a linked book
    Given the library has the linked book "Dune"
    When the user chooses delete for "Dune"
    Then the confirmation says "Dune" is removed from Golpo only and the audio file stays on the device
    And the confirm button's screen reader label is "Remove \"Dune\" from Golpo"
