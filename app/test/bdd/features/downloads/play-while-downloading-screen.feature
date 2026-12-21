# Generated copy of features/downloads/play-while-downloading-screen.feature - do not edit; run tools/bdd/sync-features.sh
@downloads @widget
Feature: Play while downloading screen
  Play is offered on the Downloads row once the first file is complete.

  @wip
  Scenario: Play after first file
    Given the Downloads tab shows "Dracula" with file 1 of 12 complete
    When the user looks at the entry
    Then "Play" is available
    And tapping "Play" starts playback of file 1

  @wip
  Scenario: No play before first file
    Given the Downloads tab shows "Dracula" with no file complete
    When the user looks at the entry
    Then no "Play" action is shown
