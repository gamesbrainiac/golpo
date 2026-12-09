# Generated copy of features/player-ui/theming-and-offline.feature - do not edit; run tools/bdd/sync-features.sh
@player-ui @widget
Feature: Theming and offline state
  The player uses the ink and amber tokens in both variants and works offline.

  @wip
  Scenario: Light theme
    Given the light theme is active
    When the player is opened
    Then text and controls meet a contrast ratio of at least 4.5 to 1

  @wip
  Scenario: Airplane mode
    Given the device is offline
    When a stored book is played
    Then playback and all player controls work
