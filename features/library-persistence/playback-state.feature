@library-persistence @domain
Feature: Playback state stored with each book
  The finished flag with the position before it, the pause time, an optional
  per-book speed and the last played time are stored, and the last played book
  can be asked for.

  @wip @LIB-105
  Scenario: Last played book
    Given book "A" was played after book "B"
    When the last played book is requested
    Then book "A" is returned

  @wip @LIB-105
  Scenario: Per-book speed and pause time persist
    Given book "A" has speed 1.5 and was paused at "10:00" two hours ago
    When the app is restarted
    Then the speed and the pause time are still stored

  @wip @LIB-105
  Scenario: Unfinish restores the position
    Given a book was marked finished at "10:00"
    When it is marked unfinished
    Then its position is "10:00" again
