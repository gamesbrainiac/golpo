# Generated copy of features/locate-by-listening/life-of-automatic-points-screen.feature - do not edit; run tools/bdd/sync-features.sh
@locate-by-listening @widget
Feature: Life of automatic points
  They can be found again, so they go sooner than the listener's own.

  @wip
  Scenario: Clear both kinds
    Given a chapter with one own and two automatic points
    When the listener chooses to clear its corrections
    Then the question names 3 corrections and all are removed after the yes
