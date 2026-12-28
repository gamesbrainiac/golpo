# Generated copy of features/locate-by-listening/the-ear-says-what-it-took-over-screen.feature - do not edit; run tools/bdd/sync-features.sh
@locate-by-listening @widget
Feature: The ear says what it took over
  A screen reader finds on the ear what the position button offered.

  Scenario: Screen reader without the position button
    Given a screen reader is on
    When the listener scrolls away while listening works
    Then it is said once that the text no longer follows, and the ear offers "Go to the estimated position", which brings it back
