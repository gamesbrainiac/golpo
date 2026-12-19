@companion-texts @domain
Feature: Unlinking keeps or deletes the file
  Unlink keeps the file as an unlinked text or deletes it with its derived data,
  and never affects the audiobook.

  @wip @TXT-108
  Scenario: Unlink and keep
    Given the library contains the book "Dracula" linked to a text
    When the user unlinks the text of "Dracula" and keeps the file
    Then the companion card state of "Dracula" is "unlinked"
    And the old text appears under unlinked texts

  @wip @TXT-108
  Scenario: Unlink and delete
    Given the library contains the book "Dracula" linked to a text of 2 MB
    When the user unlinks the text of "Dracula" and deletes the file
    Then the file, the converted cache, the matches and the reading position are removed
    And the storage usage of companion texts drops by 2 MB
