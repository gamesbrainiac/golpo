@plugin-gutenberg @tooling
Feature: Gutenberg is bundled in development builds and enabled by default
  Development builds carry the Project Gutenberg package as an example, seeded
  on first launch and restorable without network access. No finished version
  has it, whatever its contact, its policy review or the signing key says.

  Scenario: Fresh install has Gutenberg
    Given the Gutenberg plugin is loaded on the harness
    When the app is first launched with the Gutenberg bundle
    Then Project Gutenberg appears in Settings, Plugins as enabled, first-party, with the "Texts" capability chip

  Scenario: User removes then restores
    Given the Gutenberg plugin is loaded on the harness
    When the user removes Project Gutenberg and taps "Restore built-in plugins" while offline
    Then Project Gutenberg is reinstalled from the app bundle and enabled

  Scenario: Finished versions never hold Gutenberg
    Given the Gutenberg contact is Golpo's public GitHub page and the policy review is signed
    When the bundling step packs the plugins of a finished version with a production key
    Then the bundle holds no Project Gutenberg package and its index does not list it

  Scenario: Email address as contact is refused
    Given the Gutenberg contact is an email address
    When the bundling step packs the first-party plugins
    Then the bundling step refuses the Gutenberg plugin and bundles nothing
