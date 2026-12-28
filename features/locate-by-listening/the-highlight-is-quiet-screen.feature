@locate-by-listening @widget
Feature: The highlight is quiet
  A marker behind the words, and nothing else changes.

  Scenario: The text does not move
    Given the text is following the audio
    When the sentence that was heard is highlighted
    Then every line stands where it stood, nothing is drawn beside the text and only the found place was announced
