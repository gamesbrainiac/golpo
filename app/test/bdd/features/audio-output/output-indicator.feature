# Generated copy of features/audio-output/output-indicator.feature - do not edit; run tools/bdd/sync-features.sh
@audio-output @widget
Feature: Output indicator
  The current output is shown as an icon for its kind in the players, never as text
  alone, and its accessible label names the device and kind.

  @wip
  Scenario: Icon for the current kind
    Given audio plays on a Bluetooth device named "AirPods Pro"
    When the full-screen player is shown
    Then the Output control shows the Bluetooth icon

  @wip
  Scenario: Accessible label
    Given a screen reader is on and audio plays on "AirPods Pro"
    When focus moves to the Output control
    Then it reads "Output: AirPods Pro, Bluetooth"

  @wip
  Scenario: Mini player space
    Given the mini player is too narrow for the icon beside its controls
    When it is shown
    Then the icon is omitted and play/pause stays at least 44 by 44 points

  @wip
  Scenario: Output changes
    Given audio plays on the phone speaker
    When wired headphones become the output
    Then every indicator shows the headphones icon
