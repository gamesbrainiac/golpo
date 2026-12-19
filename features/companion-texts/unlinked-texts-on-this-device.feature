@companion-texts @domain
Feature: Unlinked texts on this device
  A text that remains on the device without a link can be linked again in one
  tap without a second download or copy.

  @wip @TXT-108
  Scenario: Link an unlinked text
    Given the library contains the book "Dracula"
    And an unlinked text "Dracula" is stored on the device
    When the user links the unlinked text "Dracula" to "Dracula" from the Link a text screen
    Then the book "Dracula" has exactly 1 linked text
    And no download or copy was started
