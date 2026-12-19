@companion-texts @domain
Feature: Deleting an audiobook
  Deleting an audiobook removes its link, matches and reading position and keeps
  or deletes the text as the user chooses.

  @wip @TXT-112
  Scenario: Delete and keep text
    Given the library contains the book "Dracula" linked to a text
    When the user deletes "Dracula" with the option "Also delete its text" off
    Then the book "Dracula" is deleted
    And the old text appears under unlinked texts

  @wip @TXT-112
  Scenario: Delete both
    Given the library contains the book "Dracula" linked to a text
    When the user deletes "Dracula" with the option "Also delete its text" on
    Then the book "Dracula" is deleted
    And the text file and the derived data are removed
