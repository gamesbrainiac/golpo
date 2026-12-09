@library-persistence @widget
Feature: Recover from missing files, list row and actions
  A missing book shows its state and offers recovery without losing progress.

  @wip @LIB-110
  Scenario: Missing file flagged
    When a book's file has been deleted outside the app
    Then its row shows a "File missing" state and a screen reader announces it

  @wip @LIB-110
  Scenario: Relocate the file
    When the user picks a replacement file for a missing book
    Then the book is reconnected and keeps its progress and metadata

  @wip @LIB-110
  Scenario: Remove the entry
    When the user chooses to remove a missing book
    Then its entry and progress are deleted
