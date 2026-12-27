@plugin-librivox-debrid @tooling
Feature: Provider links in the descriptor
  A ready descriptor carries the HTTPS links that the provider just handed out,
  on any public server, expires in 50 minutes, has no headers, and never
  reaches the plugin's cache.

  Scenario: Ready descriptor
    Given the LibriVox plugin is loaded on the harness
    And the download route is "torbox" and the provider has the item ready
    When the host calls getDownload for a 12-section recording
    Then every file URL is one the provider handed out, expiresAt is set and no file has headers
    And with Premiumize no URL contains the key

  Scenario: Link expired before a file starts
    Given the LibriVox plugin is loaded on the harness
    And the download route is "torbox" and the provider has the item ready
    When the host refreshes the descriptor after expiresAt
    Then the plugin asks the provider for fresh links and returns the same files with new URLs

  Scenario: Link on a server nobody listed
    Given the LibriVox plugin is loaded on the harness
    And the download route is "torbox" and TorBox returns a link on "node-3.cdn-of-the-day.net"
    When the host calls getDownload for a 12-section recording
    Then the descriptor has 12 files and one of them is on "node-3.cdn-of-the-day.net"
    And the plugin itself sent no request to "node-3.cdn-of-the-day.net"

  Scenario: Unsafe provider link refused
    Given the LibriVox plugin is loaded on the harness
    When the host calls getDownload while TorBox returns a link that starts with each of these:
      | start                               |
      | http://nexus-1.weur.tb-cdn.st       |
      | https://nexus-1.weur.tb-cdn.st:8443 |
      | https://user@nexus-1.weur.tb-cdn.st |
      | https://192.168.1.1                 |
      | https://nas.local                   |
    Then every call rejects with "network" and the message "TorBox returned a link that is not usable"
    And each call wrote one warn entry with no part of the link
    And no descriptor is returned

  Scenario: Provider answers are not cached
    Given the LibriVox plugin is loaded on the harness
    And the download route is "torbox" and a flow runs from add to ready
    When the flow has finished
    Then no host.storage key or value written by the plugin contains the key or a download link
