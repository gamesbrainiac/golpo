@plugin-open-library @tooling
Feature: Lookup by ISBN
  An ISBN-10 or ISBN-13 with a good check digit is looked up first and its
  edition leads the candidates with confidence 1.

  @wip @REF-303
  Scenario: ISBN match
    Given the Open Library plugin is loaded on the harness
    When the host looks up ISBN 978-0-14-143984-6 on Open Library
    Then the first Open Library candidate is that edition with confidence 1

  @wip @REF-303
  Scenario: Invalid ISBN falls back to text
    Given the Open Library plugin is loaded on the harness
    When the Open Library lookup has an isbn with a bad checksum and a title
    Then the plugin ignores the isbn and searches Open Library by title and authors
