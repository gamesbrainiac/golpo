# Generated copy of features/open-distribution-android/cast-unavailable.feature - do not edit; run tools/bdd/sync-features.sh
@open-distribution-android @widget
Feature: Cast degrades gracefully
  Without Cast the Play on picker lists the other outputs quietly.

  @wip
  Scenario: Cast unavailable
    When Cast cannot be initialised
    Then the "Play on" picker lists the other outputs and shows no Cast entries or error dialog
