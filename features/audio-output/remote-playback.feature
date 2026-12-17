@audio-output @domain
Feature: Remote playback
  Golpo stays the controller while a Cast receiver plays the audio itself or AirPlay
  carries the phone's audio through the system route, keeping position and speed.

  @wip @PLY-709
  Scenario: Start on a Cast speaker
    Given a book plays on the phone at 20:00
    When the user picks Cast speaker "Kitchen"
    Then "Kitchen" plays from about 20:00 and the phone is silent

  @wip @PLY-712
  Scenario: Start on AirPlay
    Given a book plays on an iPhone
    When the user picks an AirPlay speaker in the system picker
    Then the speaker plays and Golpo shows it as the current output

  @wip @PLY-709
  Scenario: Controller stays on Android
    Given Android and a book plays on "Kitchen"
    When the app is backgrounded
    Then playback continues and the controls stay available

  @wip @PLY-712
  Scenario: AirPlay stays in the background on iOS
    Given iOS and a book plays on an AirPlay speaker
    When the app is backgrounded
    Then playback continues
