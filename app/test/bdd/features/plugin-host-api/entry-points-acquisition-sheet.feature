# Generated copy of features/plugin-host-api/entry-points-acquisition-sheet.feature - do not edit; run tools/bdd/sync-features.sh
@plugin-host-api @widget
Feature: Acquisition confirmation sheet accessibility
  The host-owned confirmation sheet can be used with a screen reader.

  @wip
  Scenario: Confirmation sheet is accessible
    Given a confirmation sheet for "Dracula" from "Mock Store" costing 1 credit
    And a screen reader is on
    When a screen reader focuses the confirmation sheet
    Then it announces the title "Dracula", the plugin name "Mock Store" and the cost "1 credit"
    And the confirm and cancel buttons are at least 44 pt with labels that include the cost
