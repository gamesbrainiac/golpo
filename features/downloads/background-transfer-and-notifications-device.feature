@downloads @domain
Feature: Background transfer and notifications device
  Transfers continue in the background on a real device.

  @owner-run @wip @SRD-316
  Scenario: Backgrounded app continues
    Given a download is running on the device
    When the user leaves the app during the download
    Then transfer continues
    And the notification shows percent and title
