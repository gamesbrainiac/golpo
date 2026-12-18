# Generated copy of features/plugin-management/manifest_link_ui.feature - do not edit; run tools/bdd/sync-features.sh
@plugin-management @widget
Feature: Manifest link install errors on screen
  A failed manifest install shows its message with a Retry action that a
  screen reader announces together.

  @wip
  Scenario: Manifest link entry is accessible
    Given the manifest install failed with the message "The plugin file named in this manifest was not found next to it"
    When a screen reader focuses the manifest error message
    Then it announces the message text and the Retry action
