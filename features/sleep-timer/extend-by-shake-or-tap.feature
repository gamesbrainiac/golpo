@sleep-timer @domain
Feature: Extend by shake or tap
  An active timer can be extended by shaking the phone or tapping an extend action
  during the last minute and for 30 seconds after it fires, adding the last chosen
  duration; a shake after expiry resumes playback.

  @wip @PLY-405
  Scenario: Shake in the last minute
    Given a 15 minute timer with 40 seconds left
    And shake-to-extend is on
    When the user shakes the phone
    Then the timer is extended by 15 minutes and the fade is cancelled

  @wip @PLY-405
  Scenario: Shake after expiry
    Given the timer fired 10 seconds ago
    When the user shakes the phone
    Then playback resumes and a new timer starts

  @wip @PLY-405
  Scenario: Shake after expiry on iOS
    Given iOS and the timer fired while the app is in the background and still running
    When the user shakes the phone
    Then playback resumes and a new timer starts

  @wip @PLY-405
  Scenario: Shake disabled
    Given a 15 minute timer with 40 seconds left
    And shake-to-extend is off
    When the user shakes the phone
    Then nothing changes
