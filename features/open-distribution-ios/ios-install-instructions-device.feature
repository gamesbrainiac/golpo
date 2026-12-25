@open-distribution-ios @tooling
Feature: iOS install instructions on a device
  Mirrors the requirement "iOS install instructions" of the open-distribution-ios spec.

  @owner-run @wip @OPN-312
  Scenario: Guide steps
    When a reader follows the guide on a fresh device with AltStore
    Then the steps lead to the app installed from the source
