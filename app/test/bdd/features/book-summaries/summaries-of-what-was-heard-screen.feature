# Generated copy of features/book-summaries/summaries-of-what-was-heard-screen.feature - do not edit; run tools/bdd/sync-features.sh
@book-summaries
Feature: Summaries of what was heard
  A summary of a chapter, the story so far, a character or a place uses only text up to the furthest place heard.

  @wip @widget
  Scenario: A book without a text
    When a book has no attached text
    Then no summary is offered and the user is told that a text is needed

  @wip @widget
  Scenario: A book that was begun before
    Given a book with a known position and no recorded audio before it
    When the user opens Recap
    Then the user is asked once whether everything up to that chapter was heard, and only a yes makes it count
