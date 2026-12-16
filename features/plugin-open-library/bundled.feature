@plugin-open-library @tooling
Feature: Open Library is bundled and enabled by default
  Every app build carries the Open Library package, seeded on first launch;
  a disabled plugin is never called.

  Scenario: Fresh install
    Given the Open Library plugin is loaded on the harness
    When the app is launched for the first time with the Open Library package bundled
    Then Open Library appears in Settings, Plugins as enabled and first-party
