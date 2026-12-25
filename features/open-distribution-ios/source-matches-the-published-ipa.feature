@open-distribution-ios @tooling
Feature: Source matches the published IPA
  Mirrors the requirement "Source matches the published IPA" of the open-distribution-ios spec.

  @wip @OPN-312
  Scenario: Size mismatch
    When an entry's size differs from the asset size
    Then the release check fails

  @wip @OPN-312
  Scenario: History kept
    When release 1.5.0 is added
    Then the entries for earlier non-withdrawn versions remain
