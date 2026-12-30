@plugin-management @domain
Feature: When the choice of any website ends
  The choice is about the plugin's author, so it does not pass to another one.

  Scenario: New signing key ends the choice
    Given a plugin that lists only "api.example.org" and that the user allowed any website
    When it is updated to a version with another signing key
    Then the plugin may contact only the websites it lists

  Scenario: Update of an unsigned plugin ends the choice
    Given an unsigned plugin that lists only "api.example.org" and that the user allowed any website
    When it is updated to a new version
    Then the update screen was told that the choice ends
    And the plugin may contact only the websites it lists
