# Generated copy of features/plugin-host-api/entry-points-sign-in-sheet.feature - do not edit; run tools/bdd/sync-features.sh
@plugin-host-api @widget
Feature: Sign-in sheet
  What the listener sees in the host-owned sign-in sheet.

  @wip
  Scenario: Navigation leaves the sign-in domains
    Given an account plugin "Mock Store" with the sign-in domain "accounts.example.org"
    And its sign-in sheet is open
    When the sign-in page navigates to the domain "elsewhere.example"
    Then the sheet shows the domain "elsewhere.example" in its address bar
    And no cookies for that domain are returned to the plugin

  @wip
  Scenario: Sign-in sheet is accessible
    Given an account plugin "Mock Store" with the sign-in domain "accounts.example.org"
    And a screen reader is on
    When a screen reader user opens the sign-in sheet
    Then the sheet announces "Sign in to Mock Store"
    And the sheet shows the current domain as readable text
    And its close button has a 44 pt target and the label "Cancel sign-in"
