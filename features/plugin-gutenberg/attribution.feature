@plugin-gutenberg @tooling
Feature: Gutenberg attribution and unmodified files
  Results name Project Gutenberg as the source with a public-domain note,
  and the downloaded file is never altered by the plugin.

  @wip @TXT-408
  Scenario: Attribution shown
    Given the Gutenberg plugin is loaded on the harness
    When a Gutenberg result is displayed in the Link a text screen
    Then it shows the source "Project Gutenberg" and the public-domain note

  @wip @TXT-409
  Scenario: File unchanged
    Given the Gutenberg plugin is loaded on the harness
    When a downloaded Gutenberg file is linked
    Then its stored bytes match the downloaded bytes
