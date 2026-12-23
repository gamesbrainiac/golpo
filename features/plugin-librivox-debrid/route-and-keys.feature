@plugin-librivox-debrid @tooling
Feature: Download route and key settings
  The LibriVox manifest declares the download route and one secret key per
  provider. The route is read at every getDownload call, and a chosen provider
  without a key never falls back to the direct route.

  @wip @DBR-404
  Scenario: Fresh install downloads directly
    Given the LibriVox plugin is loaded on the harness
    When the user never opens the plugin settings and the host calls getDownload for a 12-section recording
    Then the descriptor holds archive.org URLs exactly as before this change

  @wip @DBR-403
  Scenario: Settings shown in order
    Given the LibriVox plugin is loaded on the harness
    When the user opens the LibriVox detail screen
    Then the settings rows read "Download from: LibriVox (archive.org)", "TorBox API key: Not set" and "Premiumize API key: Not set"

  @wip @DBR-404
  Scenario: TorBox chosen, no key
    Given the LibriVox plugin is loaded on the harness
    And the download route is "torbox" and no API key is set
    When the host calls getDownload for a 12-section recording
    Then getDownload rejects with "auth-required" and the message "No TorBox API key is set"
    And no request is made and the book screen offers "Plugin settings"

  @wip @DBR-404
  Scenario: Other provider's key does not count
    Given the LibriVox plugin is loaded on the harness
    And the download route is "premiumize" and only the TorBox API key is set
    When the host calls getDownload for a 12-section recording
    Then getDownload rejects with "auth-required" and the message "No Premiumize API key is set"
    And no request goes to TorBox
