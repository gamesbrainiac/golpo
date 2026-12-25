@open-distribution-ios @tooling
Feature: Live Activity extension may be removed on a device
  Mirrors the requirement "Live Activity extension may be removed" of the open-distribution-ios spec.

  @owner-run @wip @OPN-312
  Scenario: Extension present
    When the extension is installed
    Then download progress appears as a Live Activity
