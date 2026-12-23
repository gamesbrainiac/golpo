@plugin-package @domain
Feature: Secret settings schema
  A secret setting holds a key the user types, such as a provider API key. It
  has no default and needs host API 1.1 or later.

  @wip @DBR-103
  Scenario: Secret setting accepted on API 1.1
    Given a valid manifest
    And the manifest sets "apiVersion" to "1.1"
    And the manifest declares a setting "torboxApiKey" of type "secret" with default ""
    When the manifest is validated
    Then validation passes in the app and in the SDK

  @wip @DBR-103
  Scenario: Secret setting with a default value rejected
    Given a valid manifest
    And the manifest sets "apiVersion" to "1.1"
    And the manifest declares a setting "torboxApiKey" of type "secret" with default "abc123"
    When the manifest is validated
    Then validation fails with error "manifest.invalid-setting" naming "torboxApiKey"
    And the error says a secret has no default

  @wip @DBR-103
  Scenario: Secret setting rejected on API 1.0
    Given a valid manifest
    And the manifest sets "apiVersion" to "1.0"
    And the manifest declares a setting "torboxApiKey" of type "secret" with default ""
    When the manifest is validated
    Then validation fails with error "manifest.invalid-setting" naming "torboxApiKey"
    And the error says the type needs API 1.1
