@plugin-gutenberg @tooling
Feature: Search the frozen Gutenberg catalogue
  searchTexts searches the frozen index inside the sandbox by title and
  author text, with no request, and returns items with the ebook number as
  id, in pages of at most 25 with an opaque nextPage token and an optional
  language restriction.

  @wip @TXT-408
  Scenario: Search by title
    Given the Gutenberg plugin is loaded on the harness
    When the host searches Gutenberg for the title "dracula"
    Then items for matching ebooks are returned, each with at least one format, and no request is made

  @wip @TXT-408
  Scenario: Search by author
    Given the Gutenberg plugin is loaded on the harness
    When the host searches Gutenberg with empty text and author "Bram Stoker"
    Then only ebooks credited to that author are returned

  @wip @TXT-408
  Scenario: Language restriction
    Given the Gutenberg plugin is loaded on the harness
    When the host searches Gutenberg with language "de"
    Then only German-language ebooks are returned

  @wip @TXT-408
  Scenario: Next page
    Given the Gutenberg plugin is loaded on the harness
    When the host requests the Gutenberg nextPage token of a full first page
    Then following Gutenberg results are returned without repeating items

  @wip @TXT-408
  Scenario: Search while offline
    Given the Gutenberg plugin is loaded on the harness
    And the device is offline for Gutenberg
    When the host searches Gutenberg for the title "dracula"
    Then the same Gutenberg results as online are returned and no request is attempted

  @wip @TXT-408
  Scenario: No matches
    Given the Gutenberg plugin is loaded on the harness
    When no ebook in the frozen Gutenberg index matches the query
    Then searchTexts resolves with empty items and no nextPage
