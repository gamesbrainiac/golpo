@plugin-package @domain
Feature: Bundle integrity hash
  The manifest pins the bundle's SHA-256, checked at install and on every load.

  @wip @PLG-108
  Scenario: Matching hash
    Given a package whose bundle hashes to the manifest's "bundle.sha256"
    When the host checks the bundle hash
    Then integrity validation passes

  @wip @PLG-108
  Scenario: Tampered bundle at install
    Given a package whose bundle has one byte changed after "bundle.sha256" was computed
    When the host checks the bundle hash
    Then the host rejects the package with error "package.hash-mismatch"

  @wip @PLG-205
  Scenario: Bundle tampered on device after install
    Given an installed plugin
    And its stored bundle file is modified
    When the plugin is next loaded
    Then the host refuses to load it
    And the plugin is marked as "damaged"
    And reinstall is offered
