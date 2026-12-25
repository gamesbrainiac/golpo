@release-pipeline @tooling
Feature: Tag-driven release
  Mirrors the requirement "Tag-driven release" of the release-pipeline spec.

  @wip @OPN-414
  Scenario: Release tag starts the workflow
    When tag `v1.4.0` is pushed
    Then the release workflow starts for that tag

  @wip @OPN-414
  Scenario: Malformed tag
    When a tag `release-1.4` is pushed
    Then the release workflow does not run

  @wip @OPN-414
  Scenario: Tag not on the default branch
    When a release tag points to a commit that is not on the default branch
    Then the workflow fails before building
