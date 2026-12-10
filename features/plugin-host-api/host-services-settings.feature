@plugin-host-api @domain
Feature: Settings and logging services
  host.settings returns the user's values for the plugin's declared settings,
  falling back to the declared defaults.

  Scenario: Default setting returned
    Given a plugin that declares the setting "region" with the default "us"
    And the user has never changed "region"
    When the plugin reads the setting "region"
    Then it receives "us"

  Scenario: Undeclared setting key
    Given a plugin that declares the setting "region" with the default "us"
    When the plugin reads the setting "adminMode"
    Then it receives undefined
