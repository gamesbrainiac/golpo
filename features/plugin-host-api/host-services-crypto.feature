@plugin-host-api @domain
Feature: Cryptographic helpers
  host.crypto gives every plugin secure random bytes and SHA-256, with no
  permission, so that an OAuth state or a PKCE verifier never comes from
  Math.random. Bytes cross the bridge as standard base64 text.

  Scenario: Random bytes of the requested length
    Given a plugin with no permissions
    When the plugin calls host.crypto.randomBytes with 32
    Then it receives the base64 text of 32 bytes

  Scenario: Two random calls differ
    Given a plugin with no permissions
    When the plugin calls host.crypto.randomBytes with 32 twice
    Then the two results differ

  Scenario: Random length out of range is refused
    Given a plugin with no permissions
    When the plugin calls host.crypto.randomBytes with 0
    Then the call rejects with plugin-fault reason "invalid-argument"
    When the plugin calls host.crypto.randomBytes with 1025
    Then the call rejects with plugin-fault reason "invalid-argument"

  Scenario: Known SHA-256 answer
    Given a plugin with no permissions
    When the plugin calls host.crypto.sha256 with "abc"
    Then it receives the base64 text of the digest "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"

  Scenario: Crypto needs no permission
    Given a plugin whose manifest declares no network domain, no secure storage and no account capability
    When it calls host.crypto.randomBytes with 16 and host.crypto.sha256 with ""
    Then both calls succeed
