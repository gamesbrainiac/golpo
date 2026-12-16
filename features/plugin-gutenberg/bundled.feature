@plugin-gutenberg @tooling
Feature: Gutenberg is bundled in development builds and enabled by default
  Development builds carry the Project Gutenberg package, seeded on first
  launch and restorable without network access. While its contact is the
  placeholder, a release build never lists it.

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

  @wip @TXT-410
  Scenario: Placeholder contact keeps Gutenberg out of release builds
    Given the Gutenberg plugin is loaded on the harness
    And the Gutenberg contact is the placeholder
    When the bundling step packs the first-party plugins
    Then the bundled index marks Project Gutenberg as a placeholder entry, a release build does not list it and a development build still seeds it

  @wip @TXT-410
  Scenario: Real contact needs a fresh review
    Given the Gutenberg plugin is loaded on the harness
    And the Gutenberg contact is changed to a real address
    When the Gutenberg policy sign-off does not name that same contact
    Then the bundling step refuses the Gutenberg plugin and bundles nothing
