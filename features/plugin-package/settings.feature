@plugin-package @domain
Feature: Settings schema
  The manifest may declare typed settings with valid defaults; secret-typed
  settings are never allowed.

  @wip @PLG-103
  Scenario: Valid settings schema
    Given a valid manifest
    And the manifest declares a setting "region" of type "enum" with default "us" and options "us, uk, de"
    When the manifest is validated
    Then validation passes
    And the setting "region" is available to the settings screen

  @wip @PLG-103
  Scenario: Default does not match type
    Given a valid manifest
    And the manifest declares a setting "pages" of type "integer" with default "ten"
    When the manifest is validated
    Then validation fails with error "manifest.invalid-setting" naming "pages"

  @wip @PLG-103
  Scenario: Password setting rejected
    Given a valid manifest
    And the manifest declares a setting "secret" of type "password" with default ""
    When the manifest is validated
    Then validation fails with error "manifest.invalid-setting" explaining that credentials must use sign-in
