@chapter-matching @widget
Feature: Estimate boundaries and fallbacks
  Unmatched chapters get no estimated place or auto-scroll; pausing and casting leave it alone.

  Scenario: Unmatched chapter
    When the audio is in an unmatched chapter
    Then there is no estimated place, no auto-scroll and the existing note is shown

  Scenario: Pause and sleep timer
    When playback pauses or the sleep timer fires
    Then the estimated place stays at the last estimated paragraph

  Scenario: Casting
    Given playback is on a Cast speaker
    When the audio advances
    Then the estimated place and auto-scroll behave as on the phone speaker
