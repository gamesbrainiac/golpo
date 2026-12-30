@plugin-management @domain
Feature: When the choice of any website ends
  The choice is about the plugin's author, so it does not pass to another one.

  @wip @NET-103
  Scenario: New signing key ends the choice
    Given a plugin that lists only "api.example.org" and that the user allowed any website
    When it is updated to a version with another signing key
    Then the plugin may contact only the websites it lists
