@plugin-open-library @tooling
Feature: Open Library is bundled and enabled by default
  Every app build carries the Open Library package, seeded on first launch;
  a disabled plugin is never called.

  @wip @REF-307
  Scenario: Fresh install
    Given the Open Library plugin is loaded on the harness
    When the app is launched for the first time with the Open Library package bundled
    Then Open Library appears in Settings, Plugins as enabled and first-party

  @wip @REF-308
  Scenario: Disabled plugin does no lookups
    Given the Open Library plugin is loaded on the harness
    When the user disables Open Library and imports a book
    Then no request is made to Open Library and the book keeps its embedded metadata
