@plugin-host-api @domain
Feature: Text search contract
  searchTexts(query, page) returns text items with their formats and a page
  token; invalid items and formats are dropped, and texts carry no price.

  Scenario: Valid first page of texts
    Given a plugin whose text search returns 20 valid items and the next page "p2"
    When the host searches texts for "dracula" on the first page
    Then the host receives 20 text results, each with its formats
    And the host can request the next text page with "p2"

  Scenario: Unknown format is removed
    Given a plugin whose text search returns an item with the formats "epub" and "pdf"
    When the host searches texts for "dracula" on the first page
    Then the host keeps the item with only the format "epub"
    And the removed entry is logged to the plugin log

  Scenario: Item with no usable format is dropped
    Given a plugin whose text search returns an item with the formats "pdf" and "azw3"
    When the host searches texts for "dracula" on the first page
    Then the host drops the item
    And the dropped item is logged to the plugin log

  @security
  Scenario: Price or credit cost is rejected
    Given a plugin whose text search returns an item with a credit cost of 1 or a price
    When the host searches texts for "dracula" on the first page
    Then the host drops the item
    And the dropped item is logged to the plugin log
    And the host displays no price or cost

  Scenario: Invalid size is ignored
    Given a plugin whose text search returns an item with a format entry of negative or non-integer size
    When the host searches texts for "dracula" on the first page
    Then the host treats the size as unknown
    And the host keeps the format entry

  Scenario: Stable text ids
    Given a plugin whose text search returns the text "Dracula" with the id "pg345"
    When the host repeats the same text search
    Then the same text is returned with the id "pg345"
