# Generated copy of features/player-ui/playback-settings.feature - do not edit; run tools/bdd/sync-features.sh
@player-ui @widget
Feature: Playback settings
  The playback settings screen holds skip intervals, smart rewind, auto-play, mixing and volume boost.

  @wip
  Scenario: Change the forward interval
    When the user sets skip forward to 45 seconds and restarts the app
    Then the setting shows 45 and the player's forward button shows 45

  @wip
  Scenario: Settings are accessible
    Given a screen reader is on
    When the auto-play switch is focused
    Then it reads "Auto-play next book, on"
