# Generated copy of features/text-reader/reader-chrome-and-gestures.feature - do not edit; run tools/bdd/sync-features.sh
@text-reader @widget
Feature: Reader chrome and gestures
  The reader scrolls by touch, shows the chapter title and the contents and appearance
  buttons, and never lets scrolling dismiss the player.

  @wip
  Scenario: Scroll without dismissing
    Given the Text tab is open and scrolled below the top
    When the user swipes down inside the text area
    Then the text scrolls
    And the player stays open

  @wip
  Scenario: Contents list
    Given the Text tab is open on a text with 3 chapters
    When the user opens the text contents
    Then a list of the 3 chapters opens with the current chapter highlighted
    And choosing the third chapter jumps to it

  @wip
  Scenario: Contents unavailable
    Given the Text tab is open on a TXT with no detectable chapters
    When the user opens the text contents
    Then the contents list shows a single entry "Whole text"
