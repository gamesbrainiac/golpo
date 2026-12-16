# Generated copy of features/library-persistence/missing-files-ui.feature - do not edit; run tools/bdd/sync-features.sh
@library-persistence @widget
Feature: Recover from missing files, list row and actions
  A missing book shows its state and offers recovery without losing progress.

  Scenario: Missing file flagged
    When a book's file has been deleted outside the app
    Then its row shows a "File missing" state and a screen reader announces it

  Scenario: Relocate the file
    When the user picks a replacement file for a missing book
    Then the book is reconnected and keeps its progress and metadata

  Scenario: Remove the entry
    When the user chooses to remove a missing book
    Then its entry and progress are deleted

  Scenario: Find a linked file again
    Given the library has the linked book "Dune" whose file is missing
    When the user chooses "Find the file" for "Dune" and picks the file at its new place
    Then "Dune" links the picked file and keeps its progress and metadata
    And the access to the old place of "Dune" is released

  Scenario: Find the file shows progress as soon as the picker closes
    Given the library has the linked book "Dune" whose file is missing
    When the user picks the file for "Dune" and its access grant is still being checked
    Then a "Getting ready" dialog with Cancel is on screen
    And cancelling links nothing and releases the grant
