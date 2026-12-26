@open-distribution-android @tooling
Feature: Universal and per-ABI APKs
  One universal APK and three per-ABI APKs share one identity.

  Scenario: Four APKs per release
    When the release assets are listed
    Then exactly one universal and three per-ABI APKs are present

  Scenario: Inconsistent package metadata
    When the release check reads the APKs and one differs in version code
    Then the release is not published
