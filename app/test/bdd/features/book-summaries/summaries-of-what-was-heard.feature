# Generated copy of features/book-summaries/summaries-of-what-was-heard.feature - do not edit; run tools/bdd/sync-features.sh
@book-summaries
Feature: Summaries of what was heard
  A summary of a chapter, the story so far, a character or a place uses only text up to the furthest place heard.

  @wip @domain
  Scenario: Story so far without spoilers
    Given the user has heard up to the middle of chapter 6
    When the user asks for the story so far
    Then no text after that place is sent

  @wip @domain
  Scenario: A name that has not occurred
    When the user asks about a character whose name does not occur in the text heard so far
    Then the user is told so and no request is sent

  @wip @domain
  Scenario: A chapter longer than the model can read
    Given a chapter that does not fit the context size
    When the chapter is summarised
    Then it is summarised in parts and the summary covers the whole chapter

  @wip @domain
  Scenario: The server cut the text off
    When the server reports that it read far less than was sent
    Then no summary is shown and the user is told to raise the context size of the server

  @wip @domain
  Scenario: Asked again
    Given a stored summary of a chapter
    When the user asks for the same summary again and has not listened further
    Then the stored one is shown without a request

  @wip @widget
  Scenario: A book without a text
    When a book has no attached text
    Then no summary is offered and the user is told that a text is needed
