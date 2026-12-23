@plugin-librivox-debrid @tooling
Feature: No silent fallback
  A provider failure reaches the listener; the plugin never switches to the
  direct route by itself.

  @wip @DBR-404
  Scenario: Provider fails, direct not used
    Given the LibriVox plugin is loaded on the harness
    And the download route is "torbox" and the TorBox API key is set
    When TorBox answers 500 to every request
    Then getDownload rejects with "network" and the plugin makes no request for archive.org file URLs
