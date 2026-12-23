@plugin-librivox-debrid @tooling
Feature: Keys go only to their provider
  The Premiumize key goes only to www.premiumize.me and the TorBox key only to
  api.torbox.app and TorBox's download hosts; archive.org never sees a key.

  @wip @DBR-406
  Scenario: Premiumize key never sent to a CDN
    Given the LibriVox plugin is loaded on the harness
    And the download route is "premiumize" and the Premiumize API key is set
    When a Premiumize download runs from getDownload to a verified file
    Then no request to a CDN host carries the key in its URL or headers

  @wip @DBR-405
  Scenario: TorBox key only to TorBox hosts
    Given the LibriVox plugin is loaded on the harness
    And the download route is "torbox" and the TorBox API key is set
    When a TorBox download runs from getDownload to a verified file
    Then every request that carries the key goes to api.torbox.app or a host under tb-cdn.st

  @wip @DBR-405
  Scenario: No TorBox permalink in a descriptor
    Given the LibriVox plugin is loaded on the harness
    And the download route is "torbox" and the provider has the item ready
    When the host calls getDownload for a 12-section recording
    Then no file URL is on api.torbox.app

  @wip @DBR-404
  Scenario: Key never sent to archive.org
    Given the LibriVox plugin is loaded on the harness
    And the download route is "torbox" and the TorBox API key is set
    When the plugin fetches archive.org metadata or the torrent file during a provider download
    Then that request carries no Authorization header and no key
