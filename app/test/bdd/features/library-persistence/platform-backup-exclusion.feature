# Generated copy of features/library-persistence/platform-backup-exclusion.feature - do not edit; run tools/bdd/sync-features.sh
@library-persistence @widget
Feature: Audio excluded from platform backup
  Automatic cloud backup of the app leaves out the audio.

  @wip
  Scenario: Audio excluded from platform backup
    When the platform makes an automatic cloud backup of the app
    Then the audio and cover storage directories are excluded from it
