@library-import @widget
Feature: Import summary accessibility
  The import summary is announced to screen reader users.

  Scenario: Summary is accessible
    Given the app is running
    And an import finished with 2 imported files and 1 failed file
    When the import summary appears
    Then the screen reader announces "2 books imported, 1 file could not be imported"
