@audio-output @domain
Feature: Supported outputs
  Audio plays on the phone speaker, wired headphones, any connected Bluetooth device,
  AirPlay speakers on iOS and Cast speakers. Every output has a kind.

  @wip @PLY-705
  Scenario: Wired headphones
    Given USB-C headphones are plugged in
    When a book plays
    Then audio comes from the headphones and the output kind is headphones

  @wip @PLY-705
  Scenario: AirPods
    Given AirPods are connected
    When a book plays
    Then audio comes from the AirPods and the output kind is Bluetooth

  @wip @PLY-702
  Scenario: AirPlay on Android
    Given the app runs on Android
    When the picker lists outputs
    Then no AirPlay output is offered
