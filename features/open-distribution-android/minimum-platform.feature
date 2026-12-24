@open-distribution-android @tooling
Feature: Minimum platform
  The open APK supports Android 8 (API 26) and later.

  @wip @OPN-214
  Scenario: Minimum SDK check
    When CI reads the APK manifest
    Then the minimum SDK is 26
