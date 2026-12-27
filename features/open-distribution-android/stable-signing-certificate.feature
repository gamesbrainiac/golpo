@open-distribution-android @tooling
Feature: Stable signing certificate
  Every APK carries the published certificate fingerprint.

  Scenario: Fingerprint matches
    When the release check reads an APK's certificate
    Then its fingerprint equals the published one

  Scenario: Wrong key used
    When an APK is signed with a different key
    Then the release check fails and nothing is published
