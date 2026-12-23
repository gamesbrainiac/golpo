@plugin-librivox-debrid @tooling
Feature: Same files as the direct route
  With any route the plugin picks the files by the direct route's rules, takes
  every size from archive.org's metadata and sends no checksum.

  @wip @DBR-404
  Scenario: Direct route unchanged
    Given the LibriVox plugin is loaded on the harness
    And the download route is "direct"
    When the host calls getDownload for a 12-section recording
    Then each descriptor file carries its archive size and no checksum

  @wip @DBR-405
  Scenario: Provider route returns the same files
    Given the LibriVox plugin is loaded on the harness
    And the download route is "torbox" and the provider has the item ready
    When the host calls getDownload for a 12-section recording
    Then the descriptor lists the same 64 kbps files, in the same order, with the same sizes as the direct descriptor and only the URLs differ

  @wip @DBR-404
  Scenario: Provider's copy disagrees with the archive
    Given the LibriVox plugin is loaded on the harness
    And the download route is "torbox" and the provider has the item ready
    When the provider lists a chosen file with a size different from the archive metadata
    Then getDownload rejects with "network" and the message "TorBox's copy does not match archive.org"

  @wip @DBR-404
  Scenario: Provider's copy lacks a file
    Given the LibriVox plugin is loaded on the harness
    And the download route is "torbox" and the provider has the item ready
    When a chosen file is missing from the provider's file list
    Then getDownload rejects with "not-entitled" and a message naming the missing file
