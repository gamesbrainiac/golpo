@open-distribution-ios @widget
Feature: Live Activity extension may be removed
  Mirrors the requirement "Live Activity extension may be removed" of the open-distribution-ios spec.

  @wip @OPN-312
  Scenario: Extension removed
    When the app runs without the extension
    Then downloads start and finish normally and no error appears
