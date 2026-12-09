@plugin-package @domain
Feature: Declared storage permissions
  The manifest declares whether the plugin uses secure storage; account
  plugins must.

  @wip @PLG-103
  Scenario: Account plugin without secure storage is rejected
    Given a valid manifest
    And the manifest declares capabilities "account"
    And the manifest declares secure storage "false"
    When the manifest is validated
    Then validation fails with error "manifest.inconsistent-permissions"

  @wip @PLG-103
  Scenario: Plugin without secure storage
    Given a valid manifest
    And the manifest declares capabilities "search"
    And the manifest declares secure storage "false"
    When the manifest is validated
    Then validation passes
    And the permission summary lists no secure storage access
