# Generated copy of features/audio-output/picker-accessibility.feature - do not edit; run tools/bdd/sync-features.sh
@audio-output @widget
Feature: Picker accessibility
  Picker rows are labelled with name, kind and state, controls are at least 44 points,
  the picker works at 200 percent text size and output changes are announced.

  @wip
  Scenario: Row label
    Given a screen reader is on
    When focus moves to the current row
    Then it reads "AirPods Pro, Bluetooth, selected"

  @wip
  Scenario: Announcement
    Given a screen reader is on and audio plays on the speaker
    When audio moves to wired headphones
    Then it announces "Playing on headphones"

  @wip
  Scenario: Targets and text size
    Given text size is 200 percent
    When the picker is opened
    Then names wrap without clipping and each row is at least 44 points tall
