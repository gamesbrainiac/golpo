@playback-engine @domain
Feature: Configurable skip intervals
  Skip back and skip forward default to 15 and 30 seconds, can be changed in
  settings, cross file and chapter boundaries and clamp at the start and end of
  the book.

  @wip @PLY-105
  Scenario: Default skip back
    Given default playback settings
    And the position is "1:00:00"
    When the user taps skip back
    Then the position becomes "0:59:45"

  @wip @PLY-105
  Scenario: Custom skip forward
    Given the forward skip interval is set to 45 seconds
    And the position is "1:00:00"
    When the user taps skip forward
    Then the position becomes "1:00:45"

  @wip @PLY-105
  Scenario: Skip back at the start
    Given the position is "0:05"
    When the user taps skip back
    Then the position becomes "0:00"
