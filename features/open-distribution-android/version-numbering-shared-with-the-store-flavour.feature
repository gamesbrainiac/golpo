@open-distribution-android @tooling
Feature: Version numbering shared with the store flavour
  One deterministic rule gives both flavours the same version name and code.

  @wip @OPN-214
  Scenario: Same number in both flavours
    When tag `v1.4.0` is released
    Then the store and open Android builds have the same version name and version code

  @wip @OPN-214
  Scenario: Version code does not increase
    When a tag would produce a version code not greater than the highest ever released, withdrawn versions included
    Then the release fails before building

  @wip @OPN-214
  Scenario: Pre-release tag
    When tag `v1.5.0-rc.1` is released
    Then the GitHub Release is marked as a pre-release and the in-app update check ignores it
