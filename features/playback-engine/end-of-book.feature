@playback-engine @domain
Feature: End of book
  At the end of the last chapter playback stops, the book is marked finished and
  the position stays at the end until the user restarts or seeks.

  @wip @PLY-110
  Scenario: Book completes
    Given playback is within the last chapter
    When the end is reached with no next book
    Then playback stops
    And the book is marked finished

  @wip @PLY-110
  Scenario: Replay a finished book
    Given a finished book
    When the user taps play
    Then playback starts at "0:00"
    And the book is no longer marked finished
