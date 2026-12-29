@unified-search @domain
Feature: Availability badges
  Each result carries a text badge and spoken label derived from its item; a
  price availability never reaches the screen.

  Scenario: Each availability maps to a badge
    Given plugin results with the availabilities "owned", "credits 1" and "credits 2"
    Then the badges read "Owned", "1 credit" and "2 credits"

  Scenario: A free audiobook has no tag
    Given the plugin "Mock Store" returns the item "Dracula" by "Bram Stoker" with the availability "free"
    Then the item "Dracula" has no badge
    And the spoken label of "Dracula" is "Dracula, Bram Stoker, Mock Store"

  Scenario: Library results show Play
    Given the library contains the book "Dracula"
    When the user searches "dracula"
    Then the badge of "Dracula" in "In your library" reads "Play"

  Scenario: Price availability is never displayed
    Given the plugin "Mock Store" returns the item "Dracula" with a price availability
    Then the item "Dracula" is dropped
    And no price text appears in any row

  Scenario: Badge is spoken in context
    Given the plugin "Mock Store" returns the item "Dracula" by "Bram Stoker" with the availability "credits 1"
    Then the spoken label of "Dracula" is "Dracula, Bram Stoker, Mock Store, 1 credit"

  Scenario: Plugin tags are read after the badge
    Given the plugin "Mock Store" returns the item "Dracula" by "Bram Stoker" with the availability "credits 1" and the tags "M4B, Unabridged"
    Then the item "Dracula" has the tags "M4B, Unabridged"
    And the spoken label of "Dracula" is "Dracula, Bram Stoker, Mock Store, 1 credit, M4B, Unabridged"

  Scenario: A plugin cannot imitate a badge
    Given the plugin "Mock Store" returns the item "Dracula" by "Bram Stoker" with the availability "free" and the tags "Owned, In library, 2 credits"
    Then the item "Dracula" has no badge
    And the item "Dracula" has the tags ""
    And the spoken label of "Dracula" is "Dracula, Bram Stoker, Mock Store"
