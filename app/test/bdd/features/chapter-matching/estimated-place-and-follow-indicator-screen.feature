# Generated copy of features/chapter-matching/estimated-place-and-follow-indicator-screen.feature - do not edit; run tools/bdd/sync-features.sh
@chapter-matching @widget
Feature: Estimated place and follow indicator
  Nothing is drawn beside the estimated paragraph; screen readers get a label
  on it, and an "Estimated position" indicator shows whether the text follows.

  Scenario: Nothing is drawn beside the paragraph
    When the estimated paragraph is on screen
    Then nothing is drawn in the margin beside it and the paragraph text is not highlighted

  Scenario: Estimated paragraph label
    When a screen reader focuses the estimated paragraph
    Then it reads "Audio is about here"

  Scenario: Estimate off screen
    Given the user scrolled far from the estimate
    When the estimated paragraph is out of view
    Then the "Estimated position" indicator is shown as off
