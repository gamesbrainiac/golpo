# Generated copy of features/companion-texts/read-opens-the-text-tab.feature - do not edit; run tools/bdd/sync-features.sh
@companion-texts @widget
Feature: Read opens the Text tab
  Read opens the full-screen player on the Text tab, asks before switching
  books and never starts playback.

  @wip
  Scenario: Read from the card
    Given the book detail screen of the library book "Dracula" is linked to the EPUB "Dracula" of "1.1 MB" from "Project Gutenberg" with 24 of 24 chapters matched
    And the book "Dracula" is not playing
    When the user taps "Read"
    Then the player opens for "Dracula" with the Text tab selected
    And playback remains paused

  @wip
  Scenario: Another book is playing
    Given the book "Dune" is playing
    And the book detail screen of the library book "Dracula" is linked to the EPUB "Dracula" of "1.1 MB" from "Project Gutenberg" with 24 of 24 chapters matched
    When the user taps "Read"
    Then a confirmation asks whether to switch the player to "Dracula"
    And nothing changes if the user cancels the confirmation
