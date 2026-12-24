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

  Scenario: Stable ids
    Given a plugin whose search returns the book "Dracula" with the id "B001"
    When the host repeats the same search
    Then the same book is returned with the id "B001"
