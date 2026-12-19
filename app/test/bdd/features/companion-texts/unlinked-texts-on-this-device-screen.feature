# Generated copy of features/companion-texts/unlinked-texts-on-this-device-screen.feature - do not edit; run tools/bdd/sync-features.sh
@companion-texts @widget
Feature: Unlinked texts on this device screen
  Settings, Storage lists unlinked texts with their total size and lets the user
  delete them.

  @wip
  Scenario: Delete unlinked texts
    Given the Settings, Storage, Unlinked texts list shows the texts "Dracula" and "Emma"
    When the user deletes the text "Dracula" from the Unlinked texts list and confirms
    Then the file and records of "Dracula" are removed
    And the total size of the list updates

  @wip
  Scenario: Empty unlinked list
    Given the Settings, Storage, Unlinked texts list has no texts
    When the Unlinked texts list opens
    Then it shows an empty state explaining that unlinked texts appear here after Unlink with "Keep file"
