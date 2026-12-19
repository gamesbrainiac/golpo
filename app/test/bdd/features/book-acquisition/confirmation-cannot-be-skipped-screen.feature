# Generated copy of features/book-acquisition/confirmation-cannot-be-skipped-screen.feature - do not edit; run tools/bdd/sync-features.sh
@book-acquisition @widget
Feature: Confirmation cannot be skipped screen
  No setting in the app or in a plugin skips or reduces the spend confirmation.

  @wip
  Scenario: No skip setting exists
    Given the plugin "Mock Store" has an enum setting "region"
    When the user opens the settings of "Mock Store" and the app settings
    Then no option to skip or reduce spend confirmation is present
