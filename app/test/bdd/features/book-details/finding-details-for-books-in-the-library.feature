# Generated copy of features/book-details/finding-details-for-books-in-the-library.feature - do not edit; run tools/bdd/sync-features.sh
@book-details @widget
Feature: Finding details for books in the library
  The search runs only when the user starts it, can be stopped and says beforehand what is sent to which source.

  @wip
  Scenario: Several books at once
    When the user starts "Find missing details" for three books and one has no match
    Then the two others are filled or offer their matches, and the user is told that nothing was found for the third

  @wip
  Scenario: Stopped search
    When the user stops a search through the library
    Then no further book is looked up and the details found so far stay

  @wip
  Scenario: A source that needs a sign-in
    When a source needs a sign-in the user has not made
    Then the other sources are still asked and the user is told where to sign in
