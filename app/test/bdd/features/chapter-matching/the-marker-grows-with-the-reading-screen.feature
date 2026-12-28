# Generated copy of features/chapter-matching/the-marker-grows-with-the-reading-screen.feature - do not edit; run tools/bdd/sync-features.sh
@chapter-matching @widget
Feature: The marker grows with the reading
  A bar from the top of the paragraph to the place the narrator is at.

  Scenario: The bar grows as the paragraph is read
    Given the reader is following and the audio plays in the middle of a paragraph
    When the audio plays on inside the paragraph
    Then the bar still starts at the top of the paragraph and its end is further down

  Scenario: Twice the speed
    Given the reader is following and the audio plays in the middle of a paragraph
    When the listener doubles the playback speed
    Then the bar grows twice as fast

  Scenario: The bar stands still on pause
    Given the reader is following and the audio plays in the middle of a paragraph
    When the listener pauses in the middle of the paragraph
    Then the bar does not grow

  Scenario: The next paragraph starts a new bar
    Given the reader is following and the audio plays in the middle of a paragraph
    When the audio plays on into the next paragraph
    Then a short bar is at the top of the next paragraph and no other is drawn
