@plugin-librivox @tooling
Feature: LibriVox is bundled and enabled by default
  Every app build carries the LibriVox package, seeded on first launch and
  restorable without network access.

  @wip @REF-209
  Scenario: Fresh install has LibriVox
    Given the LibriVox plugin is loaded on the harness
    When the app is launched for the first time
    Then LibriVox appears in Settings, Plugins as enabled and first-party

  @wip @REF-209
  Scenario: User disables then restores
    Given the LibriVox plugin is loaded on the harness
    When the user removes LibriVox and taps "Restore built-in plugins" while offline
    Then LibriVox is reinstalled from the app bundle and enabled
