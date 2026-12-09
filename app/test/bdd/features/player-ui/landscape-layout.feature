# Generated copy of features/player-ui/landscape-layout.feature - do not edit; run tools/bdd/sync-features.sh
@player-ui @widget
Feature: Landscape layout
  In landscape the cover or text sits on the left and the controls on the right.

  @wip
  Scenario: Rotate to landscape
    Given the full-screen player is open in portrait
    When the device is rotated to "landscape"
    Then the cover sits on the left, the controls on the right and playback is not interrupted
