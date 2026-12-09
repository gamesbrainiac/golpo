# Generated copy of features/app-shell/navigation.feature - do not edit; run tools/bdd/sync-features.sh
@app-shell @widget
Feature: Primary navigation

  @wip
  Scenario: Switching tabs
    Given the app is running on the "Library" tab
    When I tap the "Search" destination
    Then the "Search" screen is shown
    And the "Search" destination is marked selected

  @wip
  Scenario: Tab state is kept
    Given the app is running on the "Library" tab
    When I scroll the Library list
    And I tap the "Settings" destination
    And I tap the "Library" destination
    Then the Library list is at the same scroll position

  @wip
  Scenario: Android back from a non-default tab
    Given the app is running on the "Downloads" tab
    When I press system back
    Then the "Library" tab is shown
    When I press system back
    Then the app is left
