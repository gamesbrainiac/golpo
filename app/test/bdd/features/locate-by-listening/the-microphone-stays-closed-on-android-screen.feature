# Generated copy of features/locate-by-listening/the-microphone-stays-closed-on-android-screen.feature - do not edit; run tools/bdd/sync-features.sh
@locate-by-listening @widget
Feature: The microphone stays closed on Android
  A device that does not keep to the book's file is not asked again.

  Scenario: The device does not keep to the book's audio
    Given listening is on, on an Android device whose recogniser does not read the book's audio
    When a recognition is stopped for it
    Then the listener reads that listening was switched off on this device, and the switch cannot be turned on again

  Scenario: The recogniser starts too slowly once
    Given listening is on, on an Android device whose recogniser once does not begin to read in time
    When a recognition is stopped for it
    Then the listener reads that it did not work and can be tried again, the switch stays on, and the next try works

  Scenario: The recogniser does not start three times in a row
    Given listening is on, on an Android device whose recogniser never begins to read
    When three recognitions in a row are stopped for it
    Then the listener reads that listening was switched off on this device, and the switch cannot be turned on again

  Scenario: Another app begins to record
    Given listening is on, on an Android device where another app begins to record
    When a recognition is stopped for it
    Then the listener reads that another app began to record, and the switch stays on
