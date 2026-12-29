# Generated copy of features/locate-by-listening/the-way-back-is-announced-screen.feature - do not edit; run tools/bdd/sync-features.sh
@locate-by-listening @widget
Feature: The way back is announced
  A screen reader says what a button would have shown.

  Scenario: Screen reader without the position button
    Given a screen reader is on
    When the listener scrolls away while listening works
    Then it is said once that the text no longer follows and that play brings it back, and play does
