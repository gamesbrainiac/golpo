@open-distribution-ios @tooling
Feature: Source is validated against a pinned schema
  Mirrors the requirement "Source is validated against a pinned schema" of the open-distribution-ios spec.

  @wip @OPN-312
  Scenario: Valid source
    When the generated source is validated
    Then validation passes

  @wip @OPN-312
  Scenario: Schema violation blocks release
    When a field has the wrong type
    Then validation fails and the release is not published

  @wip @OPN-312
  Scenario: Schema pin change
    When the pinned schema file changes
    Then the change is flagged for owner review
