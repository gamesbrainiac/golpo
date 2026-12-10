@plugin-gutenberg @tooling
Feature: Gutenberg text download descriptors
  getTextDownload returns one HTTPS file on the declared domains with no
  content key, and rejects formats or ebooks that do not exist.

  @wip @TXT-409
  Scenario: EPUB descriptor
    Given the Gutenberg plugin is loaded on the harness
    When the host requests getTextDownload("345", "epub")
    Then it receives one HTTPS file URL on www.gutenberg.org, format "epub", a size when known and no content key

  @wip @TXT-409
  Scenario: Format not offered
    Given the Gutenberg plugin is loaded on the harness
    When the host requests mobi for an ebook that has none
    Then the Gutenberg plugin rejects with "not-entitled" reason "not-found"

  @wip @TXT-409
  Scenario: Unknown ebook
    Given the Gutenberg plugin is loaded on the harness
    When the id no longer exists in the Gutenberg catalogue
    Then the Gutenberg plugin rejects with "not-entitled" reason "not-found"
