# Generated copy of features/companion-texts/companion-text-card-on-the-book-detail-screen.feature - do not edit; run tools/bdd/sync-features.sh
@companion-texts @widget
Feature: Companion text card on the book detail screen
  The book detail screen of a library audiobook shows a Companion text card
  with the link state and the actions that fit it.

  @wip
  Scenario: Unlinked card
    Given the book detail screen of the library book "Dracula" has no linked text
    When the book detail screen opens
    Then the card shows "Find a text" and "Add a file" and no Read action

  @wip
  Scenario: Linked card
    Given the book detail screen of the library book "Dracula" is linked to the EPUB "Dracula" of "1.1 MB" from "Project Gutenberg" with 24 of 24 chapters matched
    When the book detail screen opens
    Then the card shows the title "Dracula", "Project Gutenberg", "1.1 MB", "24 of 24 audio chapters matched" and Read, Change and Unlink

  @wip
  Scenario: Card is accessible
    Given a screen reader is on
    And the book detail screen of the library book "Dracula" is linked to the EPUB "Dracula" of "1.1 MB" from "Project Gutenberg" with 24 of 24 chapters matched
    When a screen reader focuses the linked card
    Then it reads "Dracula, Project Gutenberg, 1.1 MB, 24 of 24 audio chapters matched" as one sentence
    And each card action is a separate target of at least 44 points with a label naming "Dracula"
