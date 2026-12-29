@book-details @widget
Feature: Finding details for books in the library
  The search runs only when the user starts it, can be stopped and says beforehand what is sent to which source.

  @wip @MET-302
  Scenario: Several books at once
    When the user starts "Find missing details" for three books and one has no match
    Then the two others are filled or offer their matches, and the user is told that nothing was found for the third

  @wip @MET-302
  Scenario: Stopped search
    When the user stops a search through the library
    Then no further book is looked up and the details found so far stay

  @wip @MET-302
  Scenario: A source that needs a sign-in
    When a source needs a sign-in the user has not made
    Then the other sources are still asked and the user is told where to sign in
