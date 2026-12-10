@plugin-gutenberg @tooling
Feature: Search the Gutenberg catalogue
  searchTexts queries the catalogue by title and author text and returns
  items with the ebook number as id, in pages of at most 25 with an opaque
  nextPage token and an optional language restriction.

  @wip @TXT-407
  Scenario: Search by title
    Given the Gutenberg plugin is loaded on the harness
    When the host searches Gutenberg for the title "dracula"
    Then items for matching ebooks are returned, each with at least one format

  @wip @TXT-407
  Scenario: Search by author
    Given the Gutenberg plugin is loaded on the harness
    When the host searches Gutenberg with empty text and author "Bram Stoker"
    Then only ebooks credited to that author are returned

  @wip @TXT-407
  Scenario: Language restriction
    Given the Gutenberg plugin is loaded on the harness
    When the host searches Gutenberg with language "de"
    Then only German-language ebooks are returned

  @wip @TXT-407
  Scenario: Next page
    Given the Gutenberg plugin is loaded on the harness
    When the host requests the Gutenberg nextPage token of a full first page
    Then following Gutenberg results are returned without repeating items
