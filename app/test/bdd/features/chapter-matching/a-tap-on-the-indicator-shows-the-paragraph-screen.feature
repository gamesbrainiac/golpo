# Generated copy of features/chapter-matching/a-tap-on-the-indicator-shows-the-paragraph-screen.feature - do not edit; run tools/bdd/sync-features.sh
@chapter-matching @widget
Feature: A tap on the indicator shows the paragraph
  The estimated paragraph is highlighted for a moment when following is turned on.

  Scenario: The paragraph after a tap
    Given following is off
    When the user taps "Estimated position" and the text is there
    Then the estimated paragraph is highlighted, and 3 seconds later it is not

  Scenario: Nothing is highlighted when following ends
    Given the reader is following
    When the user taps "Estimated position"
    Then nothing on the page is highlighted
