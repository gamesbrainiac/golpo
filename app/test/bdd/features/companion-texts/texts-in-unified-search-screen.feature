# Generated copy of features/companion-texts/texts-in-unified-search-screen.feature - do not edit; run tools/bdd/sync-features.sh
@companion-texts @widget
Feature: Texts in unified search screen
  Choosing a text result opens the Choose an audiobook sheet, and linking starts
  the download for the chosen book.

  @wip
  Scenario: Choose an audiobook
    Given the Search tab shows the text result "Dracula" from "Project Gutenberg" and the library holds "Dracula" and "Dune"
    When the user taps the text result "Dracula"
    Then a sheet lists the library audiobooks with "Dracula" first
    And each row has the action "Link to this book"

  @wip
  Scenario: Empty library
    Given the Search tab shows the text result "Dracula" from "Project Gutenberg" and the library has no audiobooks
    When the user taps the text result "Dracula"
    Then the sheet explains that a text needs an audiobook to link to
    And the sheet offers no download

  @wip
  Scenario: Book already has a text
    Given the Search tab shows the text result "Dracula" from "Project Gutenberg" and the library holds "Dracula" linked to a text
    When the user taps the text result "Dracula" and links it to "Dracula"
    Then the replace confirmation is shown
    And nothing is downloaded before the user confirms
