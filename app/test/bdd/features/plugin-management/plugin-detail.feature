# Generated copy of features/plugin-management/plugin-detail.feature - do not edit; run tools/bdd/sync-features.sh
@plugin-management @widget
Feature: Plugin detail screen
  Tapping a plugin opens its account card, settings rows, access list,
  version, log link and Remove action.

  @wip
  Scenario: Signed-in account card
    Given the account plugin "Mock Store" is signed in as "Ada" with 120 credits and 7 owned books
    When the detail screen of "Mock Store" is opened
    Then the account card shows the display name "Ada", the credit balance "120" and the owned count "7"

  @wip
  Scenario: Account card offline
    Given the account plugin "Mock Store" has last known account values
    And the device is offline
    When the detail screen of "Mock Store" is opened
    Then the account card shows the last known values labelled with when they were updated

  @wip
  Scenario: Settings rows edit values
    Given the plugin "Mock Store" has an enum setting "region"
    When the user changes the setting "region" to "uk"
    Then the setting "region" is saved as "uk"
    And the next plugin call reads "uk" for the setting "region"

  @wip
  Scenario: Detail screen is accessible
    Given a screen reader is on
    When a screen reader traverses the detail screen of "Mock Store"
    Then each section has a heading
    And each settings row announces its label and value
    And "Remove Mock Store" is announced as a button with a 44 pt target
