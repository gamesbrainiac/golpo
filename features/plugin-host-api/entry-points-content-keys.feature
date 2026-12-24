@plugin-host-api @domain
Feature: Content-key descriptors
  A descriptor may carry a content key for a host-implemented standard cipher;
  the host decrypts and the plugin never handles downloaded bytes.

  Scenario: Supported scheme accepted
    Given a plugin allowed to fetch from "archive.org"
    And the plugin returns a descriptor with the scheme "aes-256-gcm", a 32 byte key and a 12 byte IV
    When the host requests the download of "B001"
    Then the host accepts the descriptor
    And the key is stored in secure storage tied to the book

  Scenario: Custom decryption scheme rejected
    Given a plugin allowed to fetch from "archive.org"
    And the plugin returns a descriptor with the scheme "plugin-js" or a decryption function
    When the host requests the download of "B001"
    Then the host rejects the scheme with plugin-fault reason "unsupported-cipher" and the function with plugin-fault reason "invalid-output"

  Scenario: Key never logged
    Given a plugin allowed to fetch from "archive.org"
    And the plugin returns a descriptor with a content key
    When the host requests the download of "B001"
    Then no log entry contains the key bytes
