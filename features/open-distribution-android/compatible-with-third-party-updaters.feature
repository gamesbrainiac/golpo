@open-distribution-android @tooling
Feature: Compatible with third-party updaters
  Release structure works for updaters that read GitHub Releases.

  @wip @OPN-214
  Scenario: Updater selects the APK
    When an updater filters assets by the pattern in the guide
    Then it selects exactly one APK for a device ABI or the universal APK

  @wip @OPN-214
  Scenario: Latest is stable
    When a pre-release exists newer than the last stable release
    Then the repository's "latest release" still points to the stable release
