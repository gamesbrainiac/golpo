# Generated copy of features/companion-texts/link-a-text-screen.feature - do not edit; run tools/bdd/sync-features.sh
@companion-texts @widget
Feature: Link a text screen
  Find a text and Change open the Link a text screen with a prefilled search and
  a way out when no text source is enabled.

  @wip
  Scenario: Search prefilled
    Given the library book "Dracula" by "Bram Stoker" and the enabled texts plugin "Project Gutenberg"
    When the Link a text screen opens for "Dracula"
    Then the search field contains "Dracula Bram Stoker"
    And the search starts automatically over the enabled texts plugins

  @wip
  Scenario: No texts plugin enabled
    Given no enabled plugin has the texts capability
    When the Link a text screen opens for "Dracula"
    Then it explains that no text source is enabled
    And it links to Settings, Plugins
    And it still offers "Choose a file"
