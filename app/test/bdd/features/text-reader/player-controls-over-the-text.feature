# Generated copy of features/text-reader/player-controls-over-the-text.feature - do not edit; run tools/bdd/sync-features.sh
@text-reader @widget
Feature: Player controls over the text
  In portrait the Text tab shows the player controls on a frosted panel that lies
  over the text; what is under the panel does not count as visible.

  Scenario: The text goes on under the panel
    Given the Text tab is open in portrait while a book plays
    When the user scrolls to the end of the text
    Then the text was visible under the panel on the way
    And its last line ends above the panel

  Scenario: The followed line stays above the panel
    Given the reader is following in portrait with the controls over the text
    When the audio advances past the last line above the panel
    Then the followed line is above the panel

  Scenario: Every control is on the panel
    Given the Text tab is open in portrait while a book plays
    Then every control of the player is on the panel with its spoken label
    And every control still is at 200 percent text

  Scenario: High contrast makes the panel solid
    Given the system asks for high contrast
    When the Text tab is open in portrait while a book plays
    Then nothing of the text shows through the panel
