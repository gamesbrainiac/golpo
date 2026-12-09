@player-ui @widget
Feature: Sheets and pickers in landscape
  Sheets fit landscape height, keep their primary action visible and keep playback available.

  @wip @PLY-314
  Scenario: Sleep timer sheet in landscape
    Given a phone in landscape at 200% text scale
    When the sleep timer sheet opens
    Then the presets scroll and the cancel control stays visible

  @wip @PLY-314
  Scenario: Rotate with a sheet open
    Given the bookmark sheet is open in portrait
    When the phone rotates to landscape
    Then the sheet stays open and playback is not interrupted
