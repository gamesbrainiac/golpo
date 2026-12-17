# Generated copy of features/audio-output/landscape-picker-layout.feature - do not edit; run tools/bdd/sync-features.sh
@audio-output @widget
Feature: Landscape picker layout
  In landscape the Output control stays in the controls column and the picker fits the
  height, with a scrolling list and an always visible volume control.

  @wip
  Scenario: Landscape picker
    Given the player is in landscape
    When the user taps the Output control
    Then the picker opens without covering the transport controls beyond its panel and playback continues

  @wip
  Scenario: Many outputs
    Given eight outputs are available in landscape
    When the picker is open
    Then the list scrolls and the volume control stays visible
