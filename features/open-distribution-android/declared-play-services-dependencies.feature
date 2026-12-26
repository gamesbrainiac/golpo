@open-distribution-android @tooling
Feature: Declared Play services dependencies
  Every Play services dependency of the open APK is optional and listed.

  @wip @OPN-214
  Scenario: Declared dependencies
    When the release check inspects the open APK's declared libraries
    Then every Play services dependency is optional and listed with the feature that needs it
