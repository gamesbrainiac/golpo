@open-distribution-android @widget
Feature: Updates are never silent and can be turned off
  Nothing downloads until the user taps Download, and the check can be switched off.

  @wip @OPN-214
  Scenario: Download is user-initiated
    When a new version is announced
    Then nothing is downloaded until the user taps Download

  @wip @OPN-214
  Scenario: Check turned off
    When the user turns off "Check for updates"
    Then no request is made to the releases repository, including on later launches

  @wip @OPN-214
  Scenario: Update control is accessible
    When a screen reader focuses the update banner
    Then it announces the version, the notes summary and the Download action, and the target is at least 44 pt
