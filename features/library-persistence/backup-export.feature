@library-persistence @domain
Feature: Export a library backup
  Library data and the optional sections other features register are written
  to one versioned backup file, without audio. The export control is in
  backup-controls.feature.

  @wip @LIB-111
  Scenario: Optional sections are included
    Given the bookmarks feature registered a backup section
    When the user exports
    Then the backup file contains that section beside the library data

  @wip @LIB-111
  Scenario: Export with an empty library
    When the library is empty
    Then the export still succeeds with settings only

  @wip @LIB-111
  Scenario: Export fails
    When writing the backup fails for lack of space
    Then the user sees an error and no partial file is left
