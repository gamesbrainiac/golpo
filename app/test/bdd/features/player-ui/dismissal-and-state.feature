# Generated copy of features/player-ui/dismissal-and-state.feature - do not edit; run tools/bdd/sync-features.sh
@player-ui @widget
Feature: Dismissal and state
  The full-screen player closes by swiping down or a close control and shows the engine state.

  @wip
  Scenario: Swipe down
    Given the full-screen player is open and playing
    When the user swipes down
    Then the player closes and audio continues

  @wip
  Scenario: Error state in the player
    Given a file error occurs
    When the player is open
    Then an inline error with retry and skip actions replaces the play button state
