# Generated copy of features/text-reader/epub-navigation-and-internal-links-screen.feature - do not edit; run tools/bdd/sync-features.sh
@text-reader @widget
Feature: EPUB internal links in the reader
  Following a footnote reference jumps to the note and offers a way back.

  @wip
  Scenario: Follow a footnote
    Given the Text tab is open on a chapter with a note reference
    When the user taps the note reference
    Then the reader jumps to the note
    And a Back control returns to the previous place
