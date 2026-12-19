# Generated copy of features/companion-texts/one-companion-text-per-audiobook-screen.feature - do not edit; run tools/bdd/sync-features.sh
@companion-texts @widget
Feature: One companion text per audiobook screen
  No screen of the app opens a text that is not linked to an audiobook.

  @wip
  Scenario: No standalone reading
    Given the library holds the book "Dracula" and an unlinked text "Dracula"
    When the user browses the Library tab, the Search tab and Settings
    Then no control opens a text that is not linked to an audiobook
