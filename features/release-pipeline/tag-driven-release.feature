@release-pipeline @tooling
Feature: Tag-driven release
  Mirrors the requirement "Tag-driven release" of the release-pipeline spec.

  @wip @OPN-414
  Scenario: Release run for a tag
    When the release run is started for tag `v1.4.0`
    Then it checks out and prepares exactly that tag

  @wip @OPN-414
  Scenario: Malformed tag
    When the release run is started for tag `release-1.4`
    Then it refuses the tag and builds nothing

  @wip @OPN-414
  Scenario: Tag not on the default branch
    When a release tag points to a commit that is not on the default branch
    Then the release run fails before building
