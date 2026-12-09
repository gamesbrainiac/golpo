@library-organization @domain
Feature: Search the library
  Search matches titles, authors and folder names as the user types, across all folders.

  @wip @LIB-309
  Scenario: Match by title
    Given the library has the book "Dune" in the folder path "Sci-fi / Classics" and the book "Emma" in the root
    When the user types "dun" into the search
    Then the search lists the book "Dune" with the folder path "Sci-fi / Classics"
    And the search does not list the book "Emma"
    And searching "dün" also lists the book "Dune"

  @wip @LIB-309
  Scenario: Match by author
    Given the library has the book "Dune" by "Frank Herbert" and the book "Emma" by "Jane Austen"
    When the user types "herbert" into the search
    Then the search lists the book "Dune"
    And the search does not list the book "Emma"
