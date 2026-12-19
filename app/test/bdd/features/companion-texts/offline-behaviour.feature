# Generated copy of features/companion-texts/offline-behaviour.feature - do not edit; run tools/bdd/sync-features.sh
@companion-texts @widget
Feature: Offline behaviour
  Linked texts are fully usable offline, and the Link a text screen still offers
  files and unlinked texts without a network.

  @wip
  Scenario: Reading offline
    Given the book "Dracula" has a linked text
    And the device is offline
    When the user opens the Text tab of "Dracula"
    Then the text opens
    And all reader controls work

  @wip
  Scenario: Search offline
    Given the device is offline
    And the enabled texts plugin "Project Gutenberg" is shown on the Link a text screen for "Dracula"
    When the Link a text screen opens for "Dracula"
    Then the plugin sections say "Offline"
    And "Choose a file" and the Already on this device section remain available
