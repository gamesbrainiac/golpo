# Generated copy of features/locate-by-listening/a-sure-result-becomes-an-automatic-correction-point-screen.feature - do not edit; run tools/bdd/sync-features.sh
@locate-by-listening @widget
Feature: A sure result becomes an automatic correction point
  Only a sure result bends the estimate.

  @wip
  Scenario: Free reading is not disturbed
    Given the listener has scrolled away and the text no longer follows
    When a pause finds the place
    Then the page does not move, and the text goes to the found place when following is turned on again
