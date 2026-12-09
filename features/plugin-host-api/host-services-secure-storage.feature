@plugin-host-api @domain
Feature: Private secure storage
  host.secureStorage keeps string values in the platform keychain or
  keystore, under a namespace private to the plugin.

  @wip @PLG-307
  Scenario: Token stored in the keychain
    Given an account plugin with the "secureStorage" permission
    When the plugin sets the secure key "refresh" to a token
    Then the value is stored in the platform secure store
    And the value is not in the app database or plugin storage

  @wip @PLG-307
  Scenario: Another plugin cannot read the token
    Given plugin "a" has stored the secure key "refresh"
    When a different plugin with secure storage reads the secure key "refresh"
    Then it receives null
