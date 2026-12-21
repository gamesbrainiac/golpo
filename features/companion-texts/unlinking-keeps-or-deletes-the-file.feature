@companion-texts @domain
Feature: Unlinking keeps or deletes the file
  Unlink keeps the file as an unlinked text or deletes it with its derived data,
  and never affects the audiobook.

  Scenario: Unlink and keep
    Given the library contains the book "Dracula" linked to a text
    When the user unlinks the text of "Dracula" and keeps the file
    Then the companion card state of "Dracula" is "unlinked"
    And the old text appears under unlinked texts

  Scenario: Unlink and delete
    Given the library contains the book "Dracula" linked to a text of 2 MB
    When the user unlinks the text of "Dracula" and deletes the file
    Then the file, the converted cache, the matches and the reading position are removed
    And the storage usage of companion texts drops by 2 MB

  Scenario: Relinking the kept text restores its data
    Given the library contains the book "Dracula" linked to a text with chapter matches
    When the user unlinks the text of "Dracula" and keeps the file
    And the user links the kept text of "Dracula" to "Dracula"
    Then the chapter matches, correction points and reading position of "Dracula" are restored

  Scenario: Relinking the kept text to another audiobook starts fresh
    Given the library contains the book "Dracula" linked to a text with chapter matches
    And the library also contains the book "Carmilla"
    When the user unlinks the text of "Dracula" and keeps the file
    And the user links the kept text of "Dracula" to "Carmilla"
    Then the book "Carmilla" has no chapter matches, correction points or reading position

  Scenario: Deleting the kept file removes its preserved data
    Given the library contains the book "Dracula" linked to a text with chapter matches
    When the user unlinks the text of "Dracula" and keeps the file
    And the user deletes the kept text of "Dracula"
    Then the preserved data of "Dracula" is removed

  Scenario: Deleting the audiobook removes its preserved data
    Given the library contains the book "Dracula" linked to a text with chapter matches
    When the user unlinks the text of "Dracula" and keeps the file
    And the user deletes "Dracula" with the option "Also delete its text" off
    Then the preserved data of "Dracula" is removed

  Scenario: Another text taking the link removes preserved data
    Given the library contains the book "Dracula" linked to a text with chapter matches
    When the user unlinks the text of "Dracula" and keeps the file
    And the user links a new valid text to "Dracula"
    Then the preserved data of "Dracula" is removed
