# Generated copy of features/locate-by-listening/the-switch-says-what-the-device-can-do-screen.feature - do not edit; run tools/bdd/sync-features.sh
@locate-by-listening @widget
Feature: The switch says what the device can do
  The device and the language decide whether the switch can go on.

  Scenario: Ready at once
    Given the device supports recognition in the text's language and the language data is there
    When the listener turns the switch on
    Then it is on, without a download question

  Scenario: Device language without recognition
    Given the device runs in a language it cannot recognise and a linked text is in a language that is ready
    When the listener turns the switch on
    Then it is on, without a download question

  Scenario: Device cannot recognise speech by itself
    Given the system offers no recognition on the device
    When the listener looks at the switch
    Then it cannot be turned on and the text says that this device or system version cannot do it

  @wip
  Scenario: Language is not supported
    Given the text is in a language the device cannot recognise
    When the listener opens the Text tab with the switch on
    Then "Find my place" says that this device does not recognise that language, and no recognition runs
