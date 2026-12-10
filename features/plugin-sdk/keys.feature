@plugin-sdk @tooling
Feature: Signing key handling
  keygen creates an owner-only ed25519 key pair and the CLI never reveals a
  private key.

  Scenario: Private key permissions
    Given an empty working directory
    When the author runs "golpo-plugin keygen --out dev.key"
    Then the command succeeds
    And the private key file "dev.key" is readable only by its owner
    And the output shows the public key and the key id

  Scenario: Key not echoed on failure
    Given a plugin project declaring the capabilities "search"
    And a generated signing key "dev.key"
    And the manifest sets "id" to "My Plugin"
    When the author runs "golpo-plugin sign --key dev.key"
    Then the command fails
    And the output contains no private key material

  Scenario: Missing key
    Given a plugin project declaring the capabilities "search"
    And no signing key is provided by file or environment
    When the author runs "golpo-plugin sign"
    Then the output explains how to provide a key with "--key" or "GOLPO_PLUGIN_KEY"
