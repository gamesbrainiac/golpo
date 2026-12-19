@sleep-timer @domain
Feature: Fade-out
  The volume fades to silence over the last 30 seconds of the timer, then playback
  pauses and the volume setting is restored; the fade can be turned off in settings.

  @wip @PLY-404
  Scenario: Fade then pause
    Given a timer with 30 seconds left
    When the timer ends
    Then volume ramps to silence, playback pauses, and the next play uses normal volume

  @wip @PLY-404
  Scenario: Fade disabled
    Given fade-out is off
    And a timer with 30 seconds left
    When the timer ends
    Then playback pauses at once
