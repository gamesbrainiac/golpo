@plugin-host-api @domain
Feature: Search contract
  search(query, page) returns validated items and a page token; invalid items
  are dropped one by one and prices are never supported.

  Scenario: Valid first page
    Given a plugin whose search returns 20 valid items and the next page "p2"
    When the host searches for the text "dracula" on the first page
    Then the host receives 20 results
    And the host can request the next page with "p2"

  Scenario: Invalid item is dropped
    Given a plugin whose search returns 20 items of which one has no title
    When the host searches for the text "dracula" on the first page
    Then the host keeps the other 19 results
    And the dropped item is logged to the plugin log

  Scenario: Price availability is rejected
    Given a plugin whose search returns an item with a price availability of 9.99 "USD"
    When the host searches for the text "dracula" on the first page
    Then the host drops that item
    And the dropped item is logged to the plugin log
    And the host displays no price

  Scenario: Item tags are kept
    Given a plugin for API "1.4" whose search returns an item with the tags "M4B, Unabridged"
    When the host searches for the text "dracula" on the first page
    Then the host keeps the item with the tags "M4B, Unabridged"

  Scenario: Bad item tag is dropped
    Given a plugin for API "1.4" whose search returns an item with the tags "Owned, $5, Longer than sixteen, M4B"
    When the host searches for the text "dracula" on the first page
    Then the host keeps the item with the tags "M4B"
    And one plugin log entry gives the reasons "reserved-tag, price-tag, too-long"

  Scenario: Item tags need API 1.4
    Given a plugin for API "1.3" whose search returns an item with the tags "M4B"
    When the host searches for the text "dracula" on the first page
    Then the host keeps the item with the tags ""
    And one plugin log entry gives the reasons "needs-newer-api"

  Scenario: Stable ids
    Given a plugin whose search returns the book "Dracula" with the id "B001"
    When the host repeats the same search
    Then the same book is returned with the id "B001"
