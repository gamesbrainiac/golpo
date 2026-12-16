@plugin-open-library @domain
Feature: Open Library and imported books
  The real Open Library package, answered by its recorded fixtures, is called
  for an imported book only while it is enabled, and a match below the host
  threshold never changes the book by itself.

  Scenario: Disabled plugin does no lookups
    Given the Open Library plugin is loaded on the harness
    When the user disables Open Library and imports a book
    Then no request is made to Open Library and the book keeps its embedded metadata

  Scenario: Low confidence needs the user
    Given the Open Library plugin is loaded on the harness
    When the best Open Library candidate has confidence below the host threshold
    Then the book is not changed until the user chooses an Open Library candidate
