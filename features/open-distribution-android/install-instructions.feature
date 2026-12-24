@open-distribution-android @tooling
Feature: Install instructions
  The install guide is complete and its commands run.

  @wip @OPN-214
  Scenario: Guide covers unknown sources
    When a reader follows the guide on a fresh device
    Then the guide names the setting to allow installs from the chosen app and how to revoke it afterwards

  @wip @OPN-214
  Scenario: Guide commands run
    When the documented checksum commands are run
    Then they succeed for a published release
