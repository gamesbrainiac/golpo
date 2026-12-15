@library-persistence @domain
Feature: Import a library backup
  Library data is restored from a backup file and entries are reconnected to
  audio files on the device. The merge or replace choice is in
  backup-controls.feature.

  @wip @LIB-112
  Scenario: Restore on same device
    When the user imports a backup and the audio files are present
    Then folders, order, progress and settings are restored and books are linked to their files

  @wip @LIB-112
  Scenario: Restore with missing audio
    When a backup entry has no matching audio file
    Then the entry is restored as "File missing" with progress kept

  @wip @LIB-112
  Scenario: Invalid backup file
    When the chosen file is not a valid backup
    Then nothing changes and the user sees that the file is not a Golpo backup

  @wip @LIB-112
  Scenario: Backup from a newer version
    When the backup was made by a newer format version
    Then the import is refused with an update message

  @wip @LIB-112
  Scenario: Backup with an unknown section
    Given a backup of the same format version holds a section this app does not know
    When the user imports it
    Then the known data is restored, the unknown section is skipped and the user is told it was skipped

  @wip @LIB-112
  Scenario: Restore a linked book with access kept
    Given a backup holds a book linked to the document "story.m4b"
    And Golpo holds access to the document "story.m4b" with the same size and content
    When the user imports the backup
    Then the book "story" is linked to the document "story.m4b" again

  @wip @LIB-112
  Scenario: Restore a linked book without access
    Given a backup holds a book linked to the document "story.m4b"
    And Golpo holds no access to the document "story.m4b"
    When the user imports the backup
    Then the book "story" is restored as "File missing" with progress kept
