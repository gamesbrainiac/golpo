@release-pipeline @tooling
Feature: Signed provenance
  Mirrors the requirement "Signed provenance" of the release-pipeline spec.

  Scenario: Provenance names the commit
    When the provenance file is read
    Then it names the tagged commit, the run and each asset hash

  Scenario: Signature verifies
    When a user verifies the signature with the published public key
    Then verification succeeds

  Scenario: Altered checksums
    When `SHA256SUMS` is edited after signing
    Then signature verification fails
