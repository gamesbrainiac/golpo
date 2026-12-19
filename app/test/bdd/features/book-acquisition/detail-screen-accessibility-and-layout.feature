# Generated copy of features/book-acquisition/detail-screen-accessibility-and-layout.feature - do not edit; run tools/bdd/sync-features.sh
@book-acquisition @widget
Feature: Detail screen accessibility and layout
  The detail screen reads in order, announces state changes politely and keeps its
  main action reachable at large text.

  @wip
  Scenario: Reading order
    Given a screen reader is on
    And the book detail screen of "Dracula" from "Mock Store" is open with a narrator "Alex Clarke", 24 chapters, a description and a length of 12 hours
    When a screen reader traverses the book detail screen
    Then it reads title, authors, narrator, length, size, balance, actions and description in that order

  @wip
  Scenario: State change announced
    Given a screen reader is on
    And the book detail screen of "Dracula" from "Mock Store" is open with a balance of 3 credits
    When a download of "Dracula" is enqueued from the screen
    Then a polite announcement reads "Added to downloads"
    And focus does not move

  @wip
  Scenario: Sticky action reachable
    Given the system text scale is 200%
    And the book detail screen of "Dracula" from "Mock Store" is open with a description of 5000 characters
    Then the primary action "Use 1 credit" is reachable without scrolling to the end
