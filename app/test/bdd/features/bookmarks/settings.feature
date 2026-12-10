# Generated copy of features/bookmarks/settings.feature - do not edit; run tools/bdd/sync-features.sh
@bookmarks @widget
Feature: Automatic bookmark settings
  Settings offers one switch for automatic bookmarks on play and one for long
  skips, kept across restarts.

  @wip
  Scenario: Turn off on play
    When the user turns off automatic bookmarks on play and restarts the app
    Then the switch is still off and starting playback creates no bookmark
