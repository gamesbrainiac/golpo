@plugin-host-api @domain
Feature: Host API 1.1 and secret settings
  Host API 1.1 adds host.settings.secret, the only way to read a setting of
  type secret. The value lives in the platform keychain and is redacted from
  logs.

  @wip @DBR-104
  Scenario: Plugin declaring 1.1 sees the secret reader
    Given a plugin declaring apiVersion "1.1"
    When the plugin reads host.settings.secret
    Then it is a function
    And host.apiVersion is "1.1"

  @wip @DBR-108
  Scenario: Plugin declaring 1.0 does not see the secret reader
    Given a plugin declaring apiVersion "1.0"
    When the plugin reads host.settings.secret
    Then it receives undefined
    And the SDK types make its use a compile error naming API 1.1

  @wip @DBR-104
  Scenario: Secret read through the narrow call
    Given a plugin that declares the secret setting "torboxApiKey"
    And the user has set "torboxApiKey" to "tb-key-123"
    When the plugin reads the secret "torboxApiKey"
    Then it receives "tb-key-123"

  @wip @DBR-104
  Scenario: Unset secret
    Given a plugin that declares the secret setting "premiumizeApiKey"
    When the plugin reads the secret "premiumizeApiKey"
    Then it receives null

  @wip @DBR-104
  Scenario: Secret absent from ordinary reads
    Given a plugin that declares the secret setting "torboxApiKey"
    And the user has set "torboxApiKey" to "tb-key-123"
    When the plugin reads all settings and the setting "torboxApiKey"
    Then the result of all settings has no "torboxApiKey" member
    And reading the setting "torboxApiKey" gives null

  @wip @DBR-104
  Scenario: Secret of an undeclared or non-secret key refused
    Given a plugin that declares the setting "downloadRoute" of type "enum"
    When the plugin reads the secret "downloadRoute"
    Then the call fails with plugin-fault reason "invalid-argument"

  @wip @DBR-104
  Scenario: Logged secret is redacted
    Given a plugin that declares the secret setting "torboxApiKey"
    And the user has set "torboxApiKey" to "tb-key-123"
    When the plugin reads the secret "torboxApiKey" and logs a message that contains it
    Then the stored log entry shows "[redacted]" in its place

  @wip @DBR-104
  Scenario: Secret not in a backup
    Given a plugin that declares the secret setting "torboxApiKey"
    And the user has set "torboxApiKey" to "tb-key-123"
    When the user exports a library backup
    Then no file in the backup contains "tb-key-123"
