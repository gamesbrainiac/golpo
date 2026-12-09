@playback-background @domain
Feature: Unsupported surfaces are deferred
  CarPlay, Android Auto, watch and widget surfaces are not exposed in this change.

  @wip @PLY-203
  Scenario: No car integration
    When the app is connected to a car head unit
    Then it behaves as an ordinary Bluetooth audio source
