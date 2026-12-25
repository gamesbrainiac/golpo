@open-distribution-ios @widget
Feature: Entitlements that sideloading cannot grant degrade gracefully
  Mirrors the requirement "Entitlements that sideloading cannot grant degrade gracefully" of the open-distribution-ios spec.

  @wip @OPN-312
  Scenario: Unavailable capability at run time
    When the app detects that a capability is not granted
    Then it disables the feature, explains why in plain language and does not crash
