# Generated copy of features/plugin-management/consent.feature - do not edit; run tools/bdd/sync-features.sh
@plugin-management @widget
Feature: Install consent screen
  Before anything is installed the consent screen lists what the plugin can
  access and warns about unverified plugins.

  @wip
  Scenario: Unverified warning
    Given an unsigned plugin package
    When the consent screen is opened
    Then it shows the warning "Unverified plugin — Golpo cannot confirm who made this"
    And Install is disabled until the user ticks "I understand the risk"

  @wip
  Scenario: Consent lists what the plugin can access
    Given a plugin declaring the capabilities "search" and "account"
    And the plugin declares the network domains "api.mockstore.test" and "cdn.mockstore.test"
    And the plugin declares the sign-in domain "login.mockstore.test"
    When the consent screen is opened
    Then it lists "Search its catalogue"
    And it lists "Sign in to your account and use credits with your confirmation"
    And it lists "api.mockstore.test"
    And it lists "cdn.mockstore.test"
    And it lists "Signs in at login.mockstore.test"
    And it lists "Stores sign-in tokens securely on this device"

  @wip
  Scenario: Consent lists the texts capability
    Given a plugin declaring the capabilities "texts"
    And the plugin declares the network domains "www.gutenberg.org"
    And the plugin does not use secure storage
    When the consent screen is opened
    Then it lists "Texts: find and download ebooks to read alongside audiobooks"
    And it lists "www.gutenberg.org"
    And it shows no secure-storage line

  @wip
  Scenario: Unverified account plugin gets a strong warning
    Given an unverified plugin declaring the capabilities "account"
    When the consent screen is opened
    Then it shows the warning "Unverified plugin — Golpo cannot confirm who made this"
    And it shows the warning "This plugin will ask for your store password and can use your credits. Only install it if you trust its author."
    And Install is disabled until the user ticks "I understand the risk"

  @wip
  Scenario: Consent screen supports large text
    Given the system text size is 200 percent
    And a plugin declaring the capabilities "search" and "account"
    And the plugin declares the network domains "api.mockstore.test" and "cdn.mockstore.test"
    When the consent screen is opened
    Then it reflows without truncating domains or capability lines
    And the "Install" button tap target is at least 44 points
    And the "Cancel" button tap target is at least 44 points
