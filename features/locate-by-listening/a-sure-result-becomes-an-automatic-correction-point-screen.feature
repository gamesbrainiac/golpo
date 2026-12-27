@locate-by-listening @widget
Feature: A sure result becomes an automatic correction point
  Only a sure result bends the estimate.

  @wip @LOC-602
  Scenario: Free reading is not disturbed
    Given the listener has scrolled away and the text no longer follows
    When a pause finds the place
    Then the page does not move, and the text goes to the found place when following is turned on again
