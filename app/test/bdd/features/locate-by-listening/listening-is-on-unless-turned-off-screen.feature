# Generated copy of features/locate-by-listening/listening-is-on-unless-turned-off-screen.feature - do not edit; run tools/bdd/sync-features.sh
@locate-by-listening @widget
Feature: Listening is on unless turned off
  The switch in Settings, before and after the listener has chosen.

  Scenario: On after installation
    When the listener opens Settings for the first time
    Then "Find the place by listening" is on, the sentence beside it says what it does and that the audio stays on this device, and Settings says that Golpo asks before it listens

  Scenario: Nothing runs while the switch is off
    Given the switch is off and the Text tab is showing
    When the listener pauses
    Then no audio is read for recognition and nothing in the text has moved
