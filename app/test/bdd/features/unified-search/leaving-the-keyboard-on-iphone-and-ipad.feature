# Generated copy of features/unified-search/leaving-the-keyboard-on-iphone-and-ipad.feature - do not edit; run tools/bdd/sync-features.sh
@unified-search @widget
Feature: Leaving the keyboard on iPhone and iPad
  An iPhone has no back gesture that closes the keyboard, and the keyboard
  hides the navigation bar. A touch outside the field, a drag and "Done" close
  it; the query and the results stay.

  Scenario: A touch outside the field brings the navigation bar back
    Given an iPhone with the Search tab open
    When the user taps the search field and the keyboard comes up
    Then the navigation bar is hidden
    When the user taps the empty area below the search field
    Then the keyboard is closed and the navigation bar is shown
    When I tap the "Library" destination
    Then the "Library" screen is shown

  Scenario: Dragging the results closes the keyboard
    Given an iPhone with results for "dracula" and the keyboard up
    When the user drags the results
    Then the keyboard is closed and the navigation bar is shown
    And the query "dracula" and its results are still shown

  Scenario: The touch that closes the keyboard still opens the result
    Given an iPhone with results for "dracula" and the keyboard up
    When the user taps the first result once
    Then the keyboard is closed and the navigation bar is shown
    And that result is opened

  Scenario: Done closes the keyboard
    Given an iPhone with results for "dracula" and the keyboard up
    When a screen reader user activates "Done, close the keyboard"
    Then the keyboard is closed and the navigation bar is shown
    And the query "dracula" and its results are still shown

  Scenario: Android keeps its own way
    Given an Android phone with the Search tab open
    When the user taps the search field and the keyboard comes up
    And the user taps the empty area below the search field
    Then the keyboard is still up
    And no control to close the keyboard is shown
