@release-pipeline @tooling
Feature: Artefact checksums
  Mirrors the requirement "Artefact checksums" of the release-pipeline spec.

  @wip @OPN-414
  Scenario: Checksums cover all assets
    When the file is read
    Then every public asset appears once with its hash

  @wip @OPN-414
  Scenario: Post-upload mismatch
    When a downloaded asset's hash differs from the file
    Then the publish run fails and the release stays unpublished
