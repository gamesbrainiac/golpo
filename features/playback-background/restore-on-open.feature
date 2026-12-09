@playback-background @widget
Feature: Restore on open
  Opening the app after a kill shows the last book paused at its saved position, and
  shows nothing when that book is gone.

  @wip @PLY-208
  Scenario: Reopen after kill
    Given the process was killed
    When the app is opened
    Then the mini player shows the last book at its saved position, paused

  @wip @PLY-208
  Scenario: Last book was deleted
    Given the last played book was deleted
    When the app restores state
    Then no book is loaded and the mini player is hidden
