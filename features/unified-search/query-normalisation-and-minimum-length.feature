@unified-search @domain
Feature: Query normalisation and minimum length
  Queries are trimmed, their whitespace collapsed, held back until they have two
  characters and capped at 200 characters.

  @wip @SRD-103
  Scenario: Short query does nothing
    Given the enabled search plugin "Fast Store"
    When the user types the query "d"
    Then no source is queried
    And the recent searches list is offered

  @wip @SRD-103
  Scenario: Whitespace is normalised
    Given the enabled search plugin "Fast Store"
    When the user types the query "  bram   stoker "
    Then every source receives the text "bram stoker"

  @wip @SRD-103
  Scenario: Overlong query is truncated
    Given the enabled search plugin "Fast Store"
    When the user pastes 500 characters into the query field
    Then the sources receive only the first 200 characters
