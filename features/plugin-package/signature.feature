@plugin-package @domain
Feature: Publisher signature and canonical manifest form
  An ed25519 signature over the canonical manifest binds the bundle hash to
  its publisher; the canonical form is independent of key order.

  @wip @PLG-108
  Scenario: Valid signature from known key
    Given a package signed by a publisher key the host knows
    When the host verifies the signature
    Then the package is attributed to that publisher

  @wip @PLG-108
  Scenario: Signature does not verify
    Given a package signed by a publisher key the host knows
    And the manifest is altered after signing
    When the host verifies the signature
    Then the host rejects the package with error "package.bad-signature"
    And the host does not parse the bundle

  @wip @PLG-502
  Scenario: Missing signature
    Given a well-formed archive
    And the archive has no signature file
    When the host reads the archive
    Then the package is treated as unsigned
    And it can only be installed as unverified, outside App Store-safe mode

  @wip @PLG-108
  Scenario: Reordered keys still verify
    Given a package signed by a publisher key the host knows
    And the manifest's keys are reordered without changing values
    When the host verifies the signature
    Then the package is attributed to that publisher

  @wip @PLG-105
  Scenario: Duplicate key rejected
    Given a manifest text containing the key "id" twice with different values
    When the host reads the manifest
    Then the host rejects the package with error "manifest.duplicate-key"
