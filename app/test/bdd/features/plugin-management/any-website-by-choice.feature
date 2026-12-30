# Generated copy of features/plugin-management/any-website-by-choice.feature - do not edit; run tools/bdd/sync-features.sh
@plugin-management @widget
Feature: The user allows one plugin any website
  A plugin that lists its websites can be allowed any website by the user, on
  its page, after a warning.

  @wip
  Scenario: Warning before any website is allowed
    Given an installed plugin that declares only "api.example.org"
    When the user turns on "Allow any website" on its page
    Then a warning names the plugin and what it could send to any site
    And the plugin may still contact only "api.example.org"

  @wip
  Scenario: Warning dismissed
    Given an installed plugin that declares only "api.example.org"
    When the user turns on "Allow any website" on its page
    And the user dismisses the warning
    Then the switch "Allow any website" is off
    And the plugin may still contact only "api.example.org"

  @wip
  Scenario: Allowed any website by the user
    Given an installed plugin that declares only "api.example.org"
    When the user turns on "Allow any website" on its page
    And the user confirms the warning
    Then the access list says that the user allowed it any website

  @wip
  Scenario: Switch only where it means something
    Given an installed plugin that declares "*" and one that declares no website
    When the page of each is opened
    Then neither offers "Allow any website"
