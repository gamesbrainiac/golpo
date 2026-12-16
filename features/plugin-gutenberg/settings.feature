@plugin-gutenberg @tooling
Feature: Gutenberg settings
  "EPUB without images" and "Language" are declared settings applied to
  searches and descriptors.

  @wip @TXT-405
  Scenario: Defaults
    Given the Gutenberg plugin is loaded on the harness
    When the Gutenberg plugin is installed
    Then the settings screen shows "EPUB without images" off and "Language" Any

  @wip @TXT-408
  Scenario: Setting applied
    Given the Gutenberg plugin is loaded on the harness
    When the user sets the Gutenberg Language to German
    Then subsequent Gutenberg searches are restricted to German unless the query names a language
