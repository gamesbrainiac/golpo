@plugin-open-library @tooling
Feature: Open Library candidate fields
  Candidates carry the descriptive fields the record has, whether the
  description is plain text or an object, and omit what the record lacks.

  @wip @REF-305
  Scenario: Description given as an object
    Given the Open Library plugin is loaded on the harness
    When the Open Library work's description is an object with a value field
    Then the Open Library candidate's description is that text

  @wip @REF-305
  Scenario: Sparse record
    Given the Open Library plugin is loaded on the harness
    When an Open Library record lacks publisher and language
    Then the Open Library candidate omits those fields and is still returned
