@plugin-gutenberg @tooling
Feature: Gutenberg authors and language data
  Author names become "Forename Surname" without life dates, the language is
  the first listed BCP 47 code and missing authors give an empty list.

  @wip @TXT-408
  Scenario: Name conversion
    Given the Gutenberg plugin is loaded on the harness
    When the catalogue lists "Stoker, Bram, 1847-1912"
    Then the item's author is "Bram Stoker"

  @wip @TXT-408
  Scenario: Anonymous work
    Given the Gutenberg plugin is loaded on the harness
    When the catalogue gives no author
    Then authors is empty and the item is still returned

  @wip @TXT-408
  Scenario: Language code
    Given the Gutenberg plugin is loaded on the harness
    When the catalogue lists the language as "en"
    Then the item's language is "en"
