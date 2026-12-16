@plugin-gutenberg @tooling
Feature: Gutenberg authors and language data
  The catalogue generator turns author names into "Forename Surname" without
  life dates, keeps the first listed BCP 47 language code and gives an empty
  list for missing authors.

  @wip @TXT-406
  Scenario: Name conversion
    Given the Gutenberg catalogue generator and its sample catalogue
    When the catalogue lists "Stoker, Bram, 1847-1912"
    Then the item's author is "Bram Stoker"

  @wip @TXT-406
  Scenario: Anonymous work
    Given the Gutenberg catalogue generator and its sample catalogue
    When the catalogue gives no author
    Then authors is empty and the item is still returned

  @wip @TXT-406
  Scenario: Language code
    Given the Gutenberg catalogue generator and its sample catalogue
    When the catalogue lists the language as "en"
    Then the item's language is "en"
