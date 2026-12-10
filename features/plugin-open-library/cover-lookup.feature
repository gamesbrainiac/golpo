@plugin-open-library @tooling
Feature: Open Library cover lookup
  The plugin gives a large cover address on the covers service when the
  record has one, and never downloads image bytes itself.

  @wip @REF-305
  Scenario: Cover available
    Given the Open Library plugin is loaded on the harness
    When an Open Library record has a cover id
    Then the Open Library candidate's coverUrl is an HTTPS URL on covers.openlibrary.org

  @wip @REF-305
  Scenario: No cover
    Given the Open Library plugin is loaded on the harness
    When an Open Library record has no cover
    Then the Open Library candidate has no coverUrl
