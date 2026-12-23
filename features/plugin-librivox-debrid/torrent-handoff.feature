@plugin-librivox-debrid @tooling
Feature: Handing the archive torrent to the provider
  The plugin looks for the provider's id of the item in storage, then asks the
  provider by info hash, and uploads archive.org's own torrent at most once.

  @wip @DBR-406
  Scenario: Cached at the provider
    Given the LibriVox plugin is loaded on the harness
    And the download route is "premiumize" and the provider has the item ready
    When the host calls getDownload for a 12-section recording
    Then a descriptor is returned in this call and no torrent is uploaded

  @wip @DBR-405
  Scenario: Not yet at the provider
    Given the LibriVox plugin is loaded on the harness
    And the download route is "torbox" and the provider has never seen the item
    When the host calls getDownload for a 12-section recording
    Then the archive's torrent is uploaded once and the provider's id is stored under the item identifier
    And getDownload rejects with "rate-limited" and retryAfterSeconds 30

  @wip @DBR-404
  Scenario: Asking again does not add again
    Given the LibriVox plugin is loaded on the harness
    And the download route is "torbox" and the provider id is stored and its transfer is still running
    When the host calls getDownload for a 12-section recording
    Then the plugin only reads the status and adds nothing
    And getDownload rejects with "rate-limited" and retryAfterSeconds 30

  @wip @DBR-404
  Scenario: Stored id no longer exists
    Given the LibriVox plugin is loaded on the harness
    And the download route is "torbox" and the stored provider id is unknown to the provider
    When the host calls getDownload for a 12-section recording
    Then the plugin forgets the stored id and goes through the add step again in the same call
