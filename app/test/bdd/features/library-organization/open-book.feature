# Generated copy of features/library-organization/open-book.feature - do not edit; run tools/bdd/sync-features.sh
@library-organization @widget
Feature: Open a book for listening
  Tapping a row asks the player to open the book through the launcher.

  @wip
  Scenario: Tap a book
    Given the library has the book "Dune" at 42% progress
    When the user taps the row of "Dune"
    Then the player is asked to open "Dune" at its saved position

  @wip
  Scenario: Tap a book with missing files
    Given the library has the book "Dune" whose file is missing
    When the user taps the row of "Dune"
    Then the missing-file recovery choices are offered
    And the player is not opened
