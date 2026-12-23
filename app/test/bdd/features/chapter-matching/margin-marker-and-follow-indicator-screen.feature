# Generated copy of features/chapter-matching/margin-marker-and-follow-indicator-screen.feature - do not edit; run tools/bdd/sync-features.sh
@chapter-matching @widget
Feature: Margin marker and follow indicator
  A subtle marker beside the estimated paragraph and an "Estimated position" indicator.

  @wip
  Scenario: Marker beside the paragraph
    When the estimated paragraph is on screen
    Then a marker appears in the margin beside it and the paragraph text is not highlighted

  @wip
  Scenario: Marker label
    When a screen reader focuses the marker
    Then it reads "Audio is about here"

  @wip
  Scenario: Marker off screen
    Given the user scrolled far from the estimate
    When the estimated paragraph is out of view
    Then no marker is drawn and the "Estimated position" indicator is shown as off
