@plugin-open-library @tooling
Feature: Open Library query privacy
  A lookup sends only the title, authors and ISBN the host supplied: no other
  library data, device identifiers or identifying headers.

  @wip @REF-305
  Scenario: Request content
    Given the Open Library plugin is loaded on the harness
    When an Open Library lookup runs for a title and author
    Then the recorded Open Library request contains only those values as query parameters
