@audio-output @domain
Feature: Switching outputs during playback
  The book position, speed and play state survive a change of output.

  @wip @PLY-707
  Scenario: Speaker to AirPods
    Given a book plays at 1.5× at 12:00 on the speaker
    When the user switches to AirPods
    Then playback continues from about 12:00 at 1.5× after a pause of at most one second

  @wip @PLY-707
  Scenario: Switch while paused
    Given playback is paused
    When the user switches output
    Then it stays paused at the same position
