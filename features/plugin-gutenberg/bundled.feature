@plugin-gutenberg @tooling
Feature: Gutenberg is bundled and enabled by default
  Every app build carries the Project Gutenberg package, seeded on first
  launch and restorable without network access.

  @wip @TXT-413
  Scenario: Fresh install has Gutenberg
    Given the Gutenberg plugin is loaded on the harness
    When the app is first launched with the Gutenberg bundle
    Then Project Gutenberg appears in Settings, Plugins as enabled, first-party, with the "Texts" capability chip

  @wip @TXT-413
  Scenario: User removes then restores
    Given the Gutenberg plugin is loaded on the harness
    When the user removes Project Gutenberg and taps "Restore built-in plugins" while offline
    Then Project Gutenberg is reinstalled from the app bundle and enabled
