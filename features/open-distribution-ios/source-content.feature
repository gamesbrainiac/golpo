@open-distribution-ios @tooling
Feature: Source content
  Mirrors the requirement "Source content" of the open-distribution-ios spec.

  @wip @OPN-312
  Scenario: Version entry complete
    When the source is read after release 1.4.0
    Then its newest entry has version, date, size equal to the IPA size, a download URL, minimum iOS 16.1 and notes

  @wip @OPN-312
  Scenario: Permissions described
    When the source's permission list is read
    Then it names each privacy usage and entitlement the app declares, in plain language

  @wip @OPN-312
  Scenario: Required field missing
    When a generated source lacks any required field
    Then the release check fails and names the field
