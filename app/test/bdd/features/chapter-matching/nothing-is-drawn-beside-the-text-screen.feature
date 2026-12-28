# Generated copy of features/chapter-matching/nothing-is-drawn-beside-the-text-screen.feature - do not edit; run tools/bdd/sync-features.sh
@chapter-matching @widget
Feature: Nothing is drawn beside the text
  The text follows the audio by scrolling; no bar, mark or triangle stands in
  the margin.

  Scenario: Nothing is drawn as the paragraph is read
    Given the reader is following and the audio plays in the middle of a paragraph
    When the audio plays on inside the paragraph
    Then nothing is drawn beside the text

  Scenario: The text follows at twice the speed
    Given the reader is following and the audio plays in the middle of a paragraph
    When the listener doubles the playback speed
    Then the estimated place moves twice as fast and nothing is drawn beside the text

  Scenario: Nothing is drawn on pause
    Given the reader is following and the audio plays in the middle of a paragraph
    When the listener pauses in the middle of the paragraph
    Then the estimated place stands still and nothing is drawn beside the text

  Scenario: The text follows into the next paragraph
    Given the reader is following and the audio plays in the middle of a paragraph
    When the audio plays on into the next paragraph
    Then the next paragraph is the estimated one and nothing is drawn beside the text
