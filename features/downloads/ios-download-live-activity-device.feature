@downloads @domain
Feature: iOS download Live Activity device
  The Live Activity is shown on the lock screen and in the Dynamic Island of a real iPhone.

  @owner-run @wip @SRD-328
  Scenario: Lock screen and island
    Given iOS and a download started in the app
    When the device is locked
    Then the lock screen shows the title, a progress bar, percent and "2 queued"
    And the Dynamic Island shows compact progress
