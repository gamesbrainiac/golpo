# Generated copy of features/playback-background/output-route-display.feature - do not edit; run tools/bdd/sync-features.sh
@playback-background @widget
Feature: Output route display
  The current output is shown as an icon for its kind with the device name as the
  accessible label, never as text alone.

  @wip
  Scenario: Show the active route
    Given audio is routed to a Bluetooth device named "Buds"
    When the output control is displayed
    Then it shows the Bluetooth icon with the accessible label "Output: Buds, Bluetooth"

  @wip
  Scenario: Route disappears
    Given the chosen output disconnects
    When the route changes
    Then the control shows the icon of the new active route
