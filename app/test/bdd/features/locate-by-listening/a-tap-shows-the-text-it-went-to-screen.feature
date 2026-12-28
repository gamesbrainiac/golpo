# Generated copy of features/locate-by-listening/a-tap-shows-the-text-it-went-to-screen.feature - do not edit; run tools/bdd/sync-features.sh
@locate-by-listening @widget
Feature: A tap shows the text it went to
  The sentence that was heard is highlighted for a moment, after a tap only.

  Scenario: The sentence that was heard
    Given the text is following the audio
    When the listener chooses "Find my place" and the place is found
    Then the sentence that was heard is highlighted, and 3 seconds later it is not

  Scenario: Nothing is highlighted without a tap
    Given the text is following the audio
    When a pause finds the place
    Then the text goes to the place and nothing is highlighted

  Scenario: Nothing is highlighted without a place
    Given the text is following the audio
    When the listener chooses "Find my place" and the result is not sure
    Then nothing is highlighted

  Scenario: Scrolling ends the highlight
    Given the sentence that was heard is highlighted
    When the listener scrolls the text
    Then the highlight is gone
