# Generated copy of features/locate-by-listening/play-and-pause-show-where-the-audio-is-screen.feature - do not edit; run tools/bdd/sync-features.sh
@locate-by-listening @widget
Feature: Play and pause show where the audio is
  The sentence the audio is at is highlighted for a moment.

  Scenario: The sentence that was heard
    Given the text is following the audio
    When a pause finds the place
    Then the sentence that was heard is highlighted, and 3 seconds later it is not

  Scenario: The place is known already
    Given a pause found the place a moment ago
    When the listener plays on
    Then the sentence that was heard is highlighted again, without a second recognition

  Scenario: The answer comes while the book plays on
    Given the text is following the audio
    When the listener pauses, plays on, and the place is found 8 seconds later
    Then the sentence the audio has reached by then is highlighted, not the one that was heard

  Scenario: Nothing is highlighted in a text that was scrolled away
    Given the listener has scrolled away and the text no longer follows
    When a pause finds the place
    Then nothing is highlighted

  Scenario: Nothing is highlighted without a place
    Given the text is following the audio
    When the listener pauses and the result is not sure
    Then nothing is highlighted

  Scenario: Scrolling ends the highlight
    Given the sentence that was heard is highlighted
    When the listener scrolls the text
    Then the highlight is gone
