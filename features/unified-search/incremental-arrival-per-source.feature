@unified-search @domain
Feature: Incremental arrival per source
  A section appears as soon as its source answers, without waiting for slower
  sources.

  @wip @SRD-104
  Scenario: Fast source appears first
    Given the library contains the book "Dracula"
    And the library answers after 40 ms
    And the enabled search plugin "Slow Store" that answers after 2 seconds
    When the user searches "dracula"
    And 40 ms pass on the search clock
    Then the library section holds results
    And the section of "Slow Store" is loading
