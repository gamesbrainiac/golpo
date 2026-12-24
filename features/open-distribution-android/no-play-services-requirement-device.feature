@open-distribution-android @tooling
Feature: No Google Play services requirement on a device
  The open app runs its core features on a device without Google Play services.

  @owner-run @wip @OPN-214
  Scenario: Device without Play services
    When the open app starts on a device without Google Play services
    Then it launches without errors and playback and downloads work
