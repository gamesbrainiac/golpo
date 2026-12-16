@plugin-gutenberg @tooling
Feature: Gutenberg frozen catalogue
  The plugin carries a slim index of the Project Gutenberg catalogue file,
  generated once from one download, recorded in a provenance file, never
  refreshed, and says so plainly to the listener.

  @wip @TXT-407
  Scenario: Index matches its provenance
    Given the Gutenberg plugin is loaded on the harness
    When the plugin's tests check the shipped Gutenberg index
    Then its sha256 equals the one in the provenance file, it is at most 2,000,000 bytes and its date equals the provenance date

  @wip @TXT-406
  Scenario: Only text items kept
    Given the Gutenberg catalogue generator and its sample catalogue
    When the generator reads a catalogue that also lists sound, image and data items
    Then only the items of type Text are in the index and the others are counted as dropped in the provenance

  @wip @TXT-406
  Scenario: One malformed entry
    Given the Gutenberg catalogue generator and its sample catalogue
    When the generator reads ten text rows of which one lacks a title
    Then the index holds the nine others and the provenance counts one row dropped for a missing title

  @wip @TXT-409
  Scenario: Catalogue is never refreshed
    Given the Gutenberg plugin is loaded on the harness
    When the host calls searchTexts and getTextDownload repeatedly over 30 days of clock time
    Then the Gutenberg plugin sends no request and writes nothing to its storage

  @wip @TXT-407
  Scenario: Frozen catalogue notice
    Given the Gutenberg plugin is loaded on the harness
    When the Gutenberg description is shown in plugin settings
    Then it says it is a demonstration plugin searching a frozen copy of the Project Gutenberg catalogue that is never updated, with the date of the copy
