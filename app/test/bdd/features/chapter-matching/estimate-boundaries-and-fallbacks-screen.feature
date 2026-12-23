# Generated copy of features/chapter-matching/estimate-boundaries-and-fallbacks-screen.feature - do not edit; run tools/bdd/sync-features.sh
@chapter-matching @widget
Feature: Estimate boundaries and fallbacks
  Unmatched chapters get no marker or auto-scroll; pausing and casting leave the marker alone.

  @wip
  Scenario: Unmatched chapter
    When the audio is in an unmatched chapter
    Then there is no marker, no auto-scroll and the existing note is shown

  @wip
  Scenario: Pause and sleep timer
    When playback pauses or the sleep timer fires
    Then the marker stays at the last estimated paragraph

  @wip
  Scenario: Casting
    Given playback is on a Cast speaker
    When the audio advances
    Then the marker and auto-scroll behave as on the phone speaker
