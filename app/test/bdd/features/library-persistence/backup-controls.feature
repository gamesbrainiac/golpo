# Generated copy of features/library-persistence/backup-controls.feature - do not edit; run tools/bdd/sync-features.sh
@library-persistence @widget
Feature: Backup export and import controls
  Settings offers export and import with confirmation, the share sheet and
  accessible controls.

  @wip
  Scenario: Export
    When the user chooses "Export library data"
    Then a backup file is produced and offered through the share sheet

  @wip
  Scenario: Merge or replace
    When the library is not empty
    Then the user chooses merge or replace and replace requires confirmation

  @wip
  Scenario: Backup export is accessible
    When a screen reader focuses the export and import controls
    Then each has a descriptive label and a tap target of at least 44pt
