@plugin-librivox-debrid @tooling
Feature: Provider links in the descriptor
  A ready descriptor carries HTTPS links on declared CDN hosts only, expires
  in 50 minutes, has no headers, and never reaches the plugin's cache.

  @wip @DBR-405
  Scenario: Ready descriptor
    Given the LibriVox plugin is loaded on the harness
    And the download route is "torbox" and the provider has the item ready
    When the host calls getDownload for a 12-section recording
    Then every file URL is on a declared CDN host, expiresAt is set and no file has headers
    And with Premiumize no URL contains the key

  @wip @DBR-404
  Scenario: Link expired before a file starts
    Given the LibriVox plugin is loaded on the harness
    And the download route is "torbox" and the provider has the item ready
    When the host refreshes the descriptor after expiresAt
    Then the plugin asks the provider for fresh links and returns the same files with new URLs

  @wip @DBR-404
  Scenario: Link in an unlisted TorBox region
    Given the LibriVox plugin is loaded on the harness
    And the download route is "torbox" and TorBox returns a link on "nexus-7.xyz.tb-cdn.st"
    When the host calls getDownload for a 12-section recording
    Then getDownload rejects with "not-entitled" and the message "This TorBox download server is not on the plugin's list yet: nexus-7.xyz.tb-cdn.st"
    And the activity log has one warn entry with the host name and no query
    And no descriptor is returned

  @wip @DBR-407
  Scenario: Provider answers are not cached
    Given the LibriVox plugin is loaded on the harness
    And the download route is "torbox" and a flow runs from add to ready
    When the flow has finished
    Then no host.storage key or value written by the plugin contains the key or a download link
