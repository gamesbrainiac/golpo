@unified-search @domain
Feature: Availability badges
  Each result carries a text badge and spoken label derived from its item; a
  price availability never reaches the screen.

  @wip @SRD-102
  Scenario: Each availability maps to a badge
    Given plugin results with the availabilities "owned", "free", "credits 1" and "credits 2"
    Then the badges read "Owned", "Free", "1 credit" and "2 credits"

  @wip @SRD-102
  Scenario: Library results show Play
    Given the library contains the book "Dracula"
    When the user searches "dracula"
    Then the badge of "Dracula" in "In your library" reads "Play"

  @wip @SRD-102
  Scenario: Price availability is never displayed
    Given the plugin "Mock Store" returns the item "Dracula" with a price availability
    Then the item "Dracula" is dropped
    And no price text appears in any row

  @wip @SRD-102
  Scenario: Badge is spoken in context
    Given the plugin "Mock Store" returns the item "Dracula" by "Bram Stoker" with the availability "credits 1"
    Then the spoken label of "Dracula" is "Dracula, Bram Stoker, Mock Store, 1 credit"
