@sleep-timer @domain
Feature: Auto-activate window
  A sleep timer starts automatically when playback starts within a user-set time
  window, such as 22:00 to 06:00.

  @wip @PLY-406
  Scenario: Start inside the window
    Given auto-activate is on with a 22:00 to 06:00 window and a 30 minute duration
    When playback is started at 23:15
    Then a 30 minute timer starts

  @wip @PLY-406
  Scenario: Start outside the window
    Given auto-activate is on with a 22:00 to 06:00 window and a 30 minute duration
    When playback is started at 14:00
    Then no timer starts
