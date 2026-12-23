@plugin-librivox-debrid @tooling
Feature: Provider error mapping
  Provider answers map to host codes, and never put a key, link, request URL
  or account detail in a message.

  @wip @DBR-405
  Scenario: Bad TorBox key
    Given the LibriVox plugin is loaded on the harness
    And the download route is "torbox" and the TorBox API key is set
    When TorBox answers 401 with "BAD_TOKEN"
    Then getDownload rejects with "auth-required" and the message "TorBox did not accept the API key"

  @wip @DBR-406
  Scenario: Bad Premiumize key
    Given the LibriVox plugin is loaded on the harness
    And the download route is "premiumize" and the Premiumize API key is set
    When Premiumize answers status "error" with code "authentication_failed"
    Then getDownload rejects with "auth-required" and the message "Premiumize did not accept the API key"

  @wip @DBR-406
  Scenario: Quota used up
    Given the LibriVox plugin is loaded on the harness
    And the download route is "premiumize" and the Premiumize API key is set
    When Premiumize answers status "error" with code "account_limit_reached"
    Then getDownload rejects with "not-entitled" and a message that says the Premiumize account limit is reached

  @wip @DBR-405
  Scenario: Provider rate limit
    Given the LibriVox plugin is loaded on the harness
    And the download route is "torbox" and the TorBox API key is set
    When TorBox answers 429 with "Retry-After: 45"
    Then getDownload rejects with "rate-limited" and retryAfterSeconds 45

  @wip @DBR-404
  Scenario: Provider offline
    Given the LibriVox plugin is loaded on the harness
    And the download route is "torbox" and the TorBox API key is set
    When the provider's API cannot be reached
    Then getDownload rejects with the host's "network" error, unchanged
