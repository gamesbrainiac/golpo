# Generated copy of features/downloads/dynamic-island-presentations.feature - do not edit; run tools/bdd/sync-features.sh
@downloads @widget
Feature: Dynamic Island presentations
  The Live Activity is rebuilt when the app returns after the system stopped it.

  @wip
  Scenario: Update budget exhausted or time limit reached
    Given the system stopped updating or ended the activity
    When the app is opened again
    Then the Downloads tab shows true progress
    And a new activity starts if the queue is active
