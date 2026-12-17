@audio-output @domain
Feature: Cast on iOS is foreground-only
  On iOS a Cast session needs Golpo to stay open, so the app explains it when a session
  starts and returns to the phone when the session was lost while suspended.

  @wip @PLY-720
  Scenario: Explanation on first Cast
    Given iOS and the user picks a Cast speaker
    When the session starts
    Then a note says Golpo must stay open while casting

  @wip @PLY-720
  Scenario: Return after leaving the app
    Given iOS and a book was casting while the app was suspended and the session ended
    When the user opens Golpo again
    Then the phone is the output, paused at the last position, with the message "Casting stopped while Golpo was in the background"
