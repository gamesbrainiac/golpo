# Generated copy of features/downloads/download-kinds-and-hand-off-screen.feature - do not edit; run tools/bdd/sync-features.sh
@downloads @widget
Feature: Download kinds and hand-off screen
  Text entries appear only in the Downloads tab.

  @wip
  Scenario: Text entries are quiet
    Given a text entry is downloading in the background
    When the Downloads tab is displayed
    Then only the Downloads tab shows the text entry
    And no notification or Live Activity is posted
