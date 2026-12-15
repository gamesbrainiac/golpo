@library-persistence @domain
Feature: Export a library backup
  Library data and the optional sections other features register are written
  to one versioned backup file, without audio. The export control is in
  backup-controls.feature.

  Scenario: Optional sections are included
    Given the bookmarks feature registered a backup section
    When the user exports
    Then the backup file contains that section beside the library data

  Scenario: Export with an empty library
    When the library is empty
    Then the export still succeeds with settings only

  Scenario: Export fails
    When writing the backup fails for lack of space
    Then the user sees an error and no partial file is left

  @wip @LIB-122
  Scenario: Linked books are exported by reference
    Given the library holds a book linked to the document "story.m4b"
    When the user exports the library data
    Then the backup holds the document reference, display name, size and content hash of "story.m4b"
    And the backup holds no audio
