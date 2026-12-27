@plugin-package @domain
Feature: Any website as a network permission
  The entry "*" in permissions.network means any public website. It needs host
  API 1.3, and nothing else that holds a star gains that meaning.

  Scenario: Any website accepted on API 1.3
    Given a valid manifest
    And the manifest sets "apiVersion" to "1.3"
    And the manifest declares network permissions "*, api.example.org"
    When the manifest is validated
    Then validation passes in the app and in the SDK
    And the plugin's allowlist records "*, api.example.org"

  Scenario: Any website refused below API 1.3
    Given a valid manifest
    And the manifest sets "apiVersion" to "1.2"
    And the manifest declares network permissions "*"
    When the manifest is validated
    Then validation fails with error "manifest.invalid-permission" naming "*"
    And the error says any website needs API 1.3

  Scenario: Look-alikes of any website refused
    Given a valid manifest
    And the manifest sets "apiVersion" to "1.3"
    When a manifest is validated for each network permission of "**, *.*, *x, *.co.uk"
    Then each one fails with error "manifest.invalid-permission" naming its entry

  Scenario: Any website is not a sign-in domain
    Given a valid manifest
    And the manifest sets "apiVersion" to "1.3"
    And the manifest declares capabilities "search, account"
    And the manifest declares network permissions "*"
    And the manifest declares sign-in domains "*"
    When the manifest is validated
    Then validation fails with error "manifest.invalid-permission" for field "permissions.signIn[0]"
