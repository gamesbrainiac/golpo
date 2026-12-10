# Generated copy of features/bookmarks/export.feature - do not edit; run tools/bdd/sync-features.sh
@bookmarks @widget
Feature: Export bookmarks
  The bookmarks of a book are shared as a plain text file through the system
  share sheet, and export is disabled when there is nothing to export.

  @wip
  Scenario: Export
    Given a book with three bookmarks
    When the user taps export
    Then the share sheet offers a text file with three entries

  @wip
  Scenario: Nothing to export
    Given a book without bookmarks
    When the user opens the menu
    Then export is disabled
