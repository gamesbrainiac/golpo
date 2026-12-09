@playback-engine @domain
Feature: Play, pause and resume
  A chosen book starts from its saved position, or from the beginning when it
  has none, and toggles between playing and paused on request.

  @wip @PLY-104
  Scenario: Resume from saved position
    Given a book with a saved position of "12:34"
    When the user taps play
    Then playback starts at "12:34"

  @wip @PLY-104
  Scenario: Pause keeps position
    Given a book is playing
    When the user pauses
    Then playback stops
    And the position is unchanged

  @wip @PLY-104
  Scenario: New book starts at the beginning
    Given a book that has never been played
    When the user taps play
    Then playback starts at "0:00"
