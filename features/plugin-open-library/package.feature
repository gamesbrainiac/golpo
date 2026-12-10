@plugin-open-library @tooling
Feature: Open Library package and permissions
  The plugin is a metadata-only, first-party package that may reach only
  openlibrary.org and covers.openlibrary.org.

  @wip @REF-307
  Scenario: Manifest validates
    Given the Open Library plugin is loaded on the harness
    When the Open Library package is validated by the app and the SDK
    Then both accept the Open Library package as first-party with only the metadata capability

  @wip @REF-302
  Scenario: No source capability
    Given the Open Library plugin is loaded on the harness
    When the host looks for Open Library among the plugins that can search or download
    Then Open Library is never offered and search and getDownload are never called
