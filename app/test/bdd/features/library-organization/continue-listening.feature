# Generated copy of features/library-organization/continue-listening.feature - do not edit; run tools/bdd/sync-features.sh
@library-organization @widget
Feature: Highlighted book
  The book in the player, or else the last unfinished one, has a tile in a colour of its own.

  Scenario: Highlighted tile shows the last played book
    Given the last played book is "Dune" at 42% progress
    When the library is opened
    Then the highlighted tile shows the cover of "Dune"
    And the highlighted tile shows the text "Dune"
    And the highlighted tile shows the text "42%"

  Scenario: Highlighted tile comes first
    Given the library holds "Sci-fi/, Anna, Dune, Emma" and "Dune" was played last
    When the library is opened
    Then the tiles are "Dune, Sci-fi, Anna, Emma" in this order
    And only "Dune" is highlighted

  Scenario: Highlighted book in a folder
    Given the folder "Sci-fi" holds "Anna, Dune, Emma" and "Dune" was played last
    When the user opens the folder "Sci-fi"
    Then the tiles are "Anna, Dune, Emma" in this order
    And only "Dune" is highlighted

  Scenario: Highlighted book in search results
    Given the library holds "Star A, Star B, Star C" and "Star B" was played last
    When the user types "star" into the search field
    Then the tiles are "Star A, Star B, Star C" in this order
    And only "Star B" is highlighted

  Scenario: Highlighted book in selection mode
    Given the library holds "Sci-fi/, Anna, Dune, Emma" and "Dune" was played last
    When the user starts selection mode with "Anna"
    Then the tiles are "Sci-fi, Anna, Dune, Emma" in this order
    And only "Dune" is highlighted

  Scenario: Reorder around the highlighted tile
    Given the library holds "Anna, Dune, Emma, Ulysses" and "Dune" was played last
    When the user drags the tile of "Ulysses" into the gap before the tile of "Anna"
    Then the tiles are "Dune, Ulysses, Anna, Emma" in this order
    And the stored order is "Ulysses, Anna, Dune, Emma"

  Scenario: Sound symbol only while playing
    Given the mini player is visible and playing
    And the highlighted tile shows the sound symbol
    When the user taps its play/pause button
    Then the highlighted tile shows no sound symbol

  Scenario: No book to highlight
    Given the library has the book "Dune" at 100% progress
    When the library is opened
    Then no tile is highlighted

  Scenario: Last played book deleted
    Given the last played book is "Dune" and the book "Emma" was played before it
    When the book "Dune" is deleted
    Then the highlighted tile shows the text "Emma"

  Scenario: Highlighted tile resumes playback
    Given the last played book is "Dune" at 42% progress
    When the user taps the highlighted tile
    Then the player is asked to play "Dune" from its saved position
    And the player opens

  Scenario: Highlighted tile labelled
    Given the last played book is "Dune" at 42% progress
    When a screen reader focuses the highlighted tile
    Then it is announced as "Continue listening: Dune"
    And the highlighted tile is at least 48 points high and wide
