# Generated copy of features/open-distribution-android/updates-are-never-silent-and-can-be-turned-off.feature - do not edit; run tools/bdd/sync-features.sh
@open-distribution-android @widget
Feature: Updates are never silent and can be turned off
  Nothing downloads until the user taps Download, and the check can be switched off.

  @wip
  Scenario: Download is user-initiated
    When a new version is announced
    Then nothing is downloaded until the user taps Download

  @wip
  Scenario: Check turned off
    When the user turns off "Check for updates"
    Then no request is made to the releases repository, including on later launches

  @wip
  Scenario: Update control is accessible
    When a screen reader focuses the update banner
    Then it announces the version, the notes summary and the Download action, and the target is at least 44 pt
