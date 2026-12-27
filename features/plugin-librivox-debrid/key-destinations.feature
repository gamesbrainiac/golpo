@plugin-librivox-debrid @tooling
Feature: Keys go only to their provider
  The Premiumize key goes only to www.premiumize.me and the TorBox key only to
  api.torbox.app and the server that a TorBox link names; archive.org never
  sees a key, and the plugin's own requests go to named hosts only.

    Scenario: Premiumize key never sent to a CDN
    Given the LibriVox plugin is loaded on the harness
    And the download route is "premiumize" and the Premiumize API key is set
    When a Premiumize download runs from getDownload to a verified file
    Then no request to a CDN host carries the key in its URL or headers

  Scenario: TorBox key only to TorBox and the server of its link
    Given the LibriVox plugin is loaded on the harness
    And the download route is "torbox" and the TorBox API key is set
    When a TorBox download runs from getDownload to a verified file
    Then every request that carries the key goes to api.torbox.app, and each file link is one TorBox handed out

  Scenario: Own requests stay on the named hosts
    Given the LibriVox plugin is loaded on the harness
    And the download route is "torbox" and the TorBox API key is set
    When a TorBox download runs from getDownload to a verified file
    Then every request the plugin sent went to a host its manifest names

  Scenario: No TorBox permalink in a descriptor
    Given the LibriVox plugin is loaded on the harness
    And the download route is "torbox" and the provider has the item ready
    When the host calls getDownload for a 12-section recording
    Then no file URL is on api.torbox.app

  Scenario: Key never sent to archive.org
    Given the LibriVox plugin is loaded on the harness
    And the download route is "torbox" and the TorBox API key is set
    When the plugin fetches archive.org metadata or the torrent file during a provider download
    Then that request carries no Authorization header and no key
