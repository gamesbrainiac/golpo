@unified-search @domain
Feature: Library duplicate hint
  A plugin result already in the library is marked; an exact source match opens
  the library book and a title-and-author match is only a hint.

  @wip @SRD-106
  Scenario: Exact source match
    Given the library contains the book "Dracula" recorded with the source plugin "Mock Store" and item id "b1"
    And the plugin "Mock Store" returns the item "b1" titled "Dracula" by "Bram Stoker"
    When the user searches "dracula"
    Then the row of "b1" is marked "In your library"
    And tapping the row of "b1" opens the library book "Dracula"

  @wip @SRD-106
  Scenario: Title and author match is only a hint
    Given the library contains the book "Dracula" by "Bram Stoker" with no recorded source
    And the plugin "Mock Store" returns the item "b2" titled "DRACULA" by "Bram Stoker"
    When the user searches "dracula"
    Then the row of "b2" is marked "Possibly in your library"
    And tapping the row of "b2" opens the plugin detail of "b2"

  @wip @SRD-106
  Scenario: Hint does not hide results
    Given the library contains the book "Dracula" recorded with the source plugin "Mock Store" and item id "b1"
    And the plugin "Mock Store" returns the item "b1" titled "Dracula" by "Bram Stoker"
    When the user searches "dracula"
    Then the row of "b1" remains in the section of "Mock Store"

  @wip @SRD-106
  Scenario: Hint is spoken
    Given the library contains the book "Dracula" recorded with the source plugin "Mock Store" and item id "b1"
    And the plugin "Mock Store" returns the item "b1" titled "Dracula" by "Bram Stoker"
    When the user searches "dracula"
    Then the spoken label of the row of "b1" includes "already in your library"
