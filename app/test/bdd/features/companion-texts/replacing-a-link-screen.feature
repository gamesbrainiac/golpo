# Generated copy of features/companion-texts/replacing-a-link-screen.feature - do not edit; run tools/bdd/sync-features.sh
@companion-texts @widget
Feature: Replacing a link screen
  The replace confirmation names both texts and can be cancelled.

  @wip
  Scenario: Cancel replacement
    Given the book detail screen of the library book "Dracula" is linked to the EPUB "Dracula" of "1.1 MB" from "Project Gutenberg" with 24 of 24 chapters matched
    And the user chose a new text to link over it and the replace confirmation is shown
    When the user cancels the replace confirmation
    Then no download or copy starts
