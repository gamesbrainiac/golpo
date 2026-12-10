@plugin-librivox @tooling
Feature: Search the LibriVox catalogue
  search queries the audiobooks feed by title or author and returns free
  items, at most 20 per page, with an opaque token for the next page.

  @wip @REF-204
  Scenario: Search by title
    Given the LibriVox plugin is loaded on the harness
    When the host searches "dracula" by title
    Then it receives items for the matching LibriVox recordings, each with availability "free"

  @wip @REF-204
  Scenario: Search by author
    Given the LibriVox plugin is loaded on the harness
    When the host searches with empty text and author "Bram Stoker"
    Then only recordings credited to that author are returned

  @wip @REF-204
  Scenario: Next page
    Given the LibriVox plugin is loaded on the harness
    When the first page returned a nextPage token and the host requests it
    Then the following results are returned without repeating items from the first page
