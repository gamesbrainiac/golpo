@open-distribution-ios @tooling
Feature: Background audio and downloads work when sideloaded on a device
  Mirrors the requirement "Background audio and downloads work when sideloaded" of the open-distribution-ios spec.

  @owner-run @wip @OPN-312
  Scenario: Background playback
    When the app is sent to the background during playback
    Then audio continues and lock-screen controls respond

  @owner-run @wip @OPN-312
  Scenario: Background download
    When a download is running and the app is backgrounded
    Then it continues or resumes without losing progress
