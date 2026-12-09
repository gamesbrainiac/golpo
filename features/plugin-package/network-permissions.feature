@plugin-package @domain
Feature: Declared network permissions
  The manifest lists the exact or single-level wildcard hosts the plugin may
  reach; anything broader or not a plain host name is rejected.

  @wip @PLG-104
  Scenario: Exact and wildcard domains accepted
    Given a valid manifest
    And the manifest declares network permissions "librivox.org, *.archive.org"
    When the manifest is validated
    Then validation passes
    And the plugin's allowlist records "librivox.org, *.archive.org"

  @wip @PLG-104
  Scenario: Over-broad wildcard rejected
    Given a valid manifest
    And the manifest declares network permissions "*.com"
    When the manifest is validated
    Then validation fails with error "manifest.invalid-permission" naming "*.com"

  @wip @PLG-104
  Scenario: IP literal rejected
    Given a valid manifest
    And the manifest declares network permissions "192.168.1.10"
    When the manifest is validated
    Then validation fails with error "manifest.invalid-permission" naming "192.168.1.10"
