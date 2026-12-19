@sleep-timer @domain
Feature: Countdown timing
  The timer counts real (wall-clock) time while audio is playing, not audio time, so
  it pauses with playback and does not shorten at higher speeds.

  @wip @PLY-402
  Scenario: Pausing pauses the timer
    Given a timer with 10 minutes left
    When the user pauses for 5 minutes and resumes
    Then 10 minutes remain

  @wip @PLY-402
  Scenario: Real time at higher speed
    Given a 30 minute timer and speed 2.0x
    When 30 minutes of real time pass while playing
    Then the timer fires
