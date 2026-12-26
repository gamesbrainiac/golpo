@downloads @domain
Feature: Background transfer and notifications device
  Transfers continue in the background on a real device.

  # The Android engine (WorkManager, dataSync foreground service) is built; this
  # scenario is owner-run (docs/downloads-device-checklist.md, background
  # checks). The tablet runs of 2026-12-26 are written up in docs/downloads.md.
  @owner-run
  Scenario: Backgrounded app continues
    Given a download is running on the device
    When the user leaves the app during the download
    Then transfer continues
    And the notification shows percent and title
