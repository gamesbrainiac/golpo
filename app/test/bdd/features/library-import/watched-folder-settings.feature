# Generated copy of features/library-import/watched-folder-settings.feature - do not edit; run tools/bdd/sync-features.sh
@library-import @widget
Feature: Choose the watched folder on Android
  On Android the user chooses the watched folder once in Settings.

  @wip
  Scenario: Android folder chosen
    Given the platform is Android
    And no watched folder has been chosen
    When I pick a folder with audio files in Settings with the system folder picker
    Then the audio files in that folder are imported
    And the chosen folder is kept after restart

  @wip
  Scenario: Android folder access revoked
    Given the platform is Android
    And access to the chosen folder was removed
    When the app launches
    Then the watcher is off
    And Settings offers to choose a folder again
