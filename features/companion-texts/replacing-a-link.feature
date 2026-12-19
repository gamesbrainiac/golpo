@companion-texts @domain
Feature: Replacing a link
  A new text is validated before the old link is removed, and the replaced text
  is kept as an unlinked text.

  @wip @TXT-108
  Scenario: Replace with confirmation
    Given the library contains the book "Dracula" linked to a text
    When the user links a new valid text over the existing one and confirms the replacement
    Then the new text is the link of "Dracula"
    And the chapter matches of "Dracula" are recomputed
    And the old text appears under unlinked texts

  @wip @TXT-108
  Scenario: New text fails validation
    Given the library contains the book "Dracula" linked to a text with chapter matches
    When the user links a DRM-protected file over the existing text and confirms the replacement
    Then the previous link of "Dracula" is unchanged
    And the chapter matches of "Dracula" are unchanged
