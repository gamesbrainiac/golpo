@release-pipeline @tooling
Feature: Seam for hosted attestations
  Mirrors the requirement "Seam for hosted attestations" of the release-pipeline spec.

  @wip @OPN-414
  Scenario: Release ships checksums and signatures only
    When a release runs
    Then every asset is listed in `SHA256SUMS`, the checksums and provenance are signed with the release key, no hosted attestation is published, and the release notes state how to verify the signatures

  @wip @OPN-414
  Scenario: Attestation hook is a seam
    When the attestation hook returns no records
    Then the release publishes unchanged, with the same asset list and checksums as before the call

  @wip @OPN-414
  Scenario: Attestation step fails
    When the attestation hook throws for an asset
    Then nothing is published and the failure names the asset
