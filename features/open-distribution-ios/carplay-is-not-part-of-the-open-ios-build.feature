@open-distribution-ios @tooling
Feature: CarPlay is not part of the open iOS build
  Mirrors the requirement "CarPlay is not part of the open iOS build" of the open-distribution-ios spec.

  @wip @OPN-312
  Scenario: No CarPlay entry
    When the source description and the IPA entitlements are inspected
    Then CarPlay does not appear
