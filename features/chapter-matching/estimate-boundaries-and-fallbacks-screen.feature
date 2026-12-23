@chapter-matching @widget
Feature: Estimate boundaries and fallbacks
  Unmatched chapters get no marker or auto-scroll; pausing and casting leave the marker alone.

  @wip @TXT-321
  Scenario: Unmatched chapter
    When the audio is in an unmatched chapter
    Then there is no marker, no auto-scroll and the existing note is shown

  @wip @TXT-321
  Scenario: Pause and sleep timer
    When playback pauses or the sleep timer fires
    Then the marker stays at the last estimated paragraph

  @wip @TXT-321
  Scenario: Casting
    Given playback is on a Cast speaker
    When the audio advances
    Then the marker and auto-scroll behave as on the phone speaker
