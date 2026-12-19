# Generated copy of features/book-acquisition/host-owned-confirmation-before-spending-screen.feature - do not edit; run tools/bdd/sync-features.sh
@book-acquisition @widget
Feature: Host-owned confirmation before spending screen
  The confirmation sheet is rendered by the host and read out with title, plugin and
  cost.

  @wip
  Scenario: Confirmation names everything
    Given the book detail screen of "Dracula" from "Mock Store" is open with a balance of 3 credits
    When the user taps "Use 1 credit"
    Then the sheet reads "Use 1 credit for Dracula from Mock Store?" with the buttons "Confirm" and "Cancel"

  @wip
  Scenario: Sheet is accessible
    Given a screen reader is on
    And a confirmation sheet for "Dracula" from "Mock Store" costing 1 credit
    When a screen reader focuses the confirmation sheet
    Then it announces the title "Dracula", the plugin name "Mock Store" and the cost "1 credit"
    And the confirm and cancel buttons are at least 44 pt with labels that include the cost
