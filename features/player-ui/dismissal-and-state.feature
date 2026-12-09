@player-ui @widget
Feature: Dismissal and state
  The full-screen player closes by swiping down or a close control and shows the engine state.

  @wip @PLY-306
  Scenario: Swipe down
    Given the full-screen player is open and playing
    When the user swipes down
    Then the player closes and audio continues

  @wip @PLY-308
  Scenario: Error state in the player
    Given a file error occurs
    When the player is open
    Then an inline error with retry and skip actions replaces the play button state
