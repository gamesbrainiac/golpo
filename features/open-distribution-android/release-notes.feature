@open-distribution-android @tooling
Feature: Release notes
  Notes are plain language and always carry the fingerprint.

  @wip @OPN-214
  Scenario: Notes present
    When a release is published
    Then its notes list the user-visible changes since the previous release and the fingerprint

  @wip @OPN-214
  Scenario: No user-visible changes
    When only chores changed since the previous release
    Then the notes say "Maintenance release" and still list the fingerprint
