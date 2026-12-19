@unified-search @domain
Feature: Hostile and invalid plugin results
  Pages are capped at 50 items, de-duplicated by id and kept to the section of the
  plugin that produced them.

  @wip @SRD-105
  Scenario: Oversized page is capped
    Given the enabled search plugin "Mock Store" that returns 500 items in one page
    When the user searches "dracula"
    Then the section of "Mock Store" holds 50 items
    And the truncation is logged to the log of "Mock Store"

  @wip @SRD-105
  Scenario: Wholly invalid response
    Given the enabled search plugin "Mock Store" whose every item fails validation
    And the enabled search plugin "Fast Store"
    When the user searches "dracula"
    Then the section of "Mock Store" shows "Mock Store returned results Golpo could not read"
    And the section of "Fast Store" holds results

  @wip @SRD-105
  Scenario: Duplicate ids are collapsed
    Given the enabled search plugin "Mock Store" that returns two items with the id "b1"
    When the user searches "dracula"
    Then the section of "Mock Store" shows only the first item with the id "b1"
