@open-distribution-ios @tooling
Feature: Refresh constraint is stated and supported
  Mirrors the requirement "Refresh constraint is stated and supported" of the open-distribution-ios spec.

  @wip @OPN-312
  Scenario: Install guide explains refresh
    When a reader follows the guide
    Then it states the 7-day refresh, the active app limit and what happens when a refresh is missed
