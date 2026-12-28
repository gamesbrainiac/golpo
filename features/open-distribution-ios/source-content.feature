@open-distribution-ios @tooling
Feature: Source content
  Mirrors the requirement "Source content" of the open-distribution-ios spec.

  Scenario: Version entry complete
    When the source is read after release 1.4.0
    Then its newest entry has version, date, size equal to the IPA size, a download URL, minimum iOS 16.1 and notes

  Scenario: Permissions described
    When the source's permission list is read
    Then it names each privacy usage and entitlement the app declares, in plain language

  Scenario: Required field missing
    When a generated source lacks any required field
    Then the release check fails and names the field
