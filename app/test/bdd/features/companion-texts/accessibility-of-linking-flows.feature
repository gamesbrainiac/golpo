# Generated copy of features/companion-texts/accessibility-of-linking-flows.feature - do not edit; run tools/bdd/sync-features.sh
@companion-texts @widget
Feature: Accessibility of linking flows
  Linking controls have labels, 44 point targets and announced outcomes, and the
  screens reflow at 200 percent text size.

  @wip
  Scenario: Result row semantics
    Given a screen reader is on
    And the Link a text screen shows the text result "Dracula" by "Bram Stoker" in "English" from "Project Gutenberg" in the formats "EPUB 1.1 MB and TXT 800 KB"
    When a screen reader focuses the text result "Dracula"
    Then it reads "Dracula, Bram Stoker, English, EPUB 1.1 MB and TXT 800 KB, Free text" as one phrase

  @wip
  Scenario: Outcome announced
    Given a screen reader is on
    And the book detail screen of the library book "Dracula" has no linked text
    When a link to "Dracula" completes
    Then a live-region announcement reads "Text linked to Dracula"
    When a link to "Dracula" fails
    Then a live-region announcement states the failure

  @wip
  Scenario: Large text
    Given the system text scale is 200%
    When the Link a text screen opens for "Dracula"
    Then no text is clipped
    And every action remains reachable
