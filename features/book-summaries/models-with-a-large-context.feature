@book-summaries
Feature: Models with a large context
  The user SHALL be able to choose a context size of up to 1,000,000 tokens.

  @wip @SUM-704 @domain
  Scenario: A context of a million tokens
    When the user chose 1,000,000 tokens and a chapter fits
    Then the chapter is sent in one request and is not cut into parts
