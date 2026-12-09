# Generated copy of features/playback-background/system-media-controls-tap.feature - do not edit; run tools/bdd/sync-features.sh
@playback-background @widget
Feature: Tapping the media controls
  Tapping the body of the media notification or lock-screen card opens the player.

  @wip
  Scenario: Tap opens the player
    Given the media notification or lock-screen card is shown
    When the user taps its body
    Then Golpo opens on the full-screen player for that book
