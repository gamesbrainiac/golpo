@open-distribution-ios @tooling
Feature: Live Activity extension may be removed
  Mirrors the requirement "Live Activity extension may be removed" of the open-distribution-ios spec.

  @wip @OPN-312
  Scenario: Build tested without extension
    When the iOS build check builds a simulator app with the extension target removed
    Then the app launches and the extension-absent journey passes
