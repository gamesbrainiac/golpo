# Generated copy of features/plugin-management/any-website.feature - do not edit; run tools/bdd/sync-features.sh
@plugin-management @widget
Feature: Any-website access on the plugin screens
  A plugin that is not limited to a list of websites says so plainly before it
  is installed and on its detail screen.

  Scenario: Consent says any website
    Given a plugin declaring the capabilities "search"
    And the plugin declares the network domains "*" and "api.example.org"
    And the plugin does not use secure storage
    When the consent screen is opened
    Then it lists "Can contact any website"
    And it lists "This plugin isn't limited to a list of websites. It can send what you type into it to any site."
    And it lists "api.example.org"

  Scenario: Consent names keys with any-website access
    Given a plugin declaring the secret settings "torboxApiKey" labelled "TorBox API key" and "premiumizeApiKey" labelled "Premiumize API key"
    And the plugin declares the network domains "*"
    When the consent screen is opened
    Then it lists "This plugin isn't limited to a list of websites. It can send what you type into it, including keys you enter, to any site."
    And no text says that keys go only to listed websites

  Scenario: Detail screen says any website
    Given the installed plugin "Mock Store" may contact any website
    When the detail screen of "Mock Store" is opened
    Then the access list says "Can contact any website" and explains it

  Scenario: Any-website line is accessible
    Given the system text size is 200 percent
    And a plugin declaring the capabilities "search"
    And the plugin declares the network domains "*" and "api.example.org"
    When the consent screen is opened
    Then the any-website line and its explanation are read as one item
    And it reflows without truncating domains or capability lines
