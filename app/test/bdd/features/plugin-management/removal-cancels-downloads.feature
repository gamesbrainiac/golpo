# Generated copy of features/plugin-management/removal-cancels-downloads.feature - do not edit; run tools/bdd/sync-features.sh
@plugin-management @widget
Feature: Removing a plugin cancels its in-progress downloads
  The remove confirmation says how many of the plugin's downloads are in
  progress and will be cancelled; finished books stay.

  Scenario: Removal with no downloads in progress keeps its wording
    Given the plugin "Mock Store" has 0 downloads in progress
    When the user opens the remove confirmation of "Mock Store"
    Then the confirmation has no sentence about downloads

  Scenario: Removal states how many downloads will be cancelled
    Given the plugin "Mock Store" has 3 downloads in progress
    When the user opens the remove confirmation of "Mock Store"
    Then the confirmation says "3 downloads from this plugin are in progress and will be cancelled."

  Scenario: Confirming removal cancels the in-progress downloads
    Given the plugin "Mock Store" has 2 downloads in progress
    When the user opens the remove confirmation of "Mock Store"
    And the user confirms the removal in the dialog
    Then the 2 downloads are cancelled and the result says "Removed Mock Store. 2 downloads cancelled."

  Scenario: Cancelling the remove dialog cancels nothing
    Given the plugin "Mock Store" has 2 downloads in progress
    When the user opens the remove confirmation of "Mock Store"
    And the user cancels the dialog
    Then no download is cancelled and the plugin stays installed
