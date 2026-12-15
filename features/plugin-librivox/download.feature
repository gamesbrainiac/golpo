@plugin-librivox @tooling
Feature: Free download descriptors
  getDownload returns one MP3 file per chapter on the archive's domains, with
  sizes from the archive's file metadata, and never a content key.

  Scenario: Per-chapter files
    Given the LibriVox plugin is loaded on the harness
    When the host requests the download for a 12-section recording
    Then it receives 12 ordered file entries with sizes and 12 chapter titles and no content key

  Scenario: File without a known size
    Given the LibriVox plugin is loaded on the harness
    When the archive lists no size for one section
    Then the plugin rejects with "not-entitled" and no reason instead of returning a partial descriptor
    And the rejection message names the file without a known size

  Scenario: Section missing from the archive
    Given the LibriVox plugin is loaded on the harness
    When a section's audio file cannot be found in the archive metadata
    Then the plugin rejects with "not-entitled" and no reason instead of returning a partial descriptor
    And the rejection message names the incomplete recording
