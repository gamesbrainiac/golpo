# Generated copy of features/library-import/import-summary-accessibility.feature - do not edit; run tools/bdd/sync-features.sh
@library-import @widget
Feature: Import summary accessibility
  The import summary is announced to screen reader users.

  @wip
  Scenario: Summary is accessible
    Given the app is running
    And an import finished with 2 imported files and 1 failed file
    When the import summary appears
    Then the screen reader announces "2 files imported, 1 file failed"
