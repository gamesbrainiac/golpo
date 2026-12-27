# Generated copy of features/locate-by-listening/listening-is-a-choice-off-by-default-screen.feature - do not edit; run tools/bdd/sync-features.sh
@locate-by-listening @widget
Feature: Listening is a choice, off by default
  Nobody is listened for before the listener has asked for it.

  @wip
  Scenario: Off after installation
    When the listener opens Settings for the first time
    Then "Find the place by listening" is off and the sentence beside it says what it does and that the audio stays on this device

  @wip
  Scenario: Nothing runs while the switch is off
    Given the switch is off and the Text tab is showing
    When the listener pauses
    Then no audio is read for recognition and "Find my place" is not shown
