@open-distribution-ios @tooling
Feature: Source and IPA formats are not a store listing
  Mirrors the requirement "Source and IPA formats are not a store listing" of the open-distribution-ios spec.

  @wip @OPN-312
  Scenario: Source lists one app
    When the source is parsed
    Then it lists exactly one app with the open bundle id
