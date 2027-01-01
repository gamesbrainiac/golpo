@book-summaries
Feature: The story so far from the whole text
  The user SHALL be able to choose, for an AI source, that the story so far is made from the whole text heard instead of the chapter summaries. The option SHALL be off by default and SHALL say that it takes longer and can cost more.

  @wip @SUM-706 @domain
  Scenario: Off by default
    When the user has not turned the option on
    Then the story so far is made from the chapter summaries

  @wip @SUM-706 @domain
  Scenario: The whole text fits
    When the option is on and the text heard fits the context size
    Then the story so far is made from that text in one request, and no text after the furthest place heard is sent

  @wip @SUM-706 @domain
  Scenario: The whole text does not fit
    When the option is on and the text heard does not fit the context size
    Then the story so far is made from the chapter summaries and the user is told so
