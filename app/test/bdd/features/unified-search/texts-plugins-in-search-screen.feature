# Generated copy of features/unified-search/texts-plugins-in-search-screen.feature - do not edit; run tools/bdd/sync-features.sh
@unified-search @widget
Feature: Texts plugins in search screen
  A text result is read out with its source, its "free text" label and formats.

  @wip
  Scenario: Text result is labelled
    Given a screen reader is on
    And the Search tab shows the text result "Dracula" by "Bram Stoker" from "Project Gutenberg" in the formats "EPUB and HTML"
    When the screen reader focuses the result "Dracula"
    Then it reads "Dracula, Bram Stoker, Project Gutenberg, free text, EPUB and HTML"
