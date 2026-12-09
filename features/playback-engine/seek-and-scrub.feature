@playback-engine @domain
Feature: Seek and scrub
  The user can seek to any position in the book timeline, including while
  paused, and the target is clamped to the range from the start to the book
  duration.

  @wip @PLY-104
  Scenario: Scrub while playing
    Given a book is playing
    When the user drags the scrubber to "30:00"
    Then playback continues from "30:00"

  @wip @PLY-104
  Scenario: Seek beyond the end is clamped
    Given a book of duration "5:00:00"
    When a seek to "6:00:00" is requested
    Then the position becomes "5:00:00"
    And the end-of-book behaviour applies

  @wip @PLY-104
  Scenario: Seek while paused
    Given a book is paused
    When the user seeks to "10:00"
    Then the position becomes "10:00"
    And playback stays paused
