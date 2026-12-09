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
