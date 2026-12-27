# Generated copy of features/locate-by-listening/permission-and-language-data-are-asked-for-screen.feature - do not edit; run tools/bdd/sync-features.sh
@locate-by-listening @widget
Feature: Permission and language data are asked for
  Nothing is asked for or loaded before the listener wants the feature.

  @wip
  Scenario: Language data needs a download
    Given the language is supported but its data is not on the device
    When the listener turns the switch on
    Then a question says that the system downloads the language data, and nothing is loaded before the listener agrees

  @wip
  Scenario: Download refused or failed
    Given the question about language data is open
    When the listener cancels, or the device is offline
    Then the switch stays off and says that the language data is missing, with a way to try again

  @wip
  Scenario: Permission refused
    Given the system asks for a permission
    When the listener refuses it
    Then the switch is off, says which permission is missing and offers the system settings
