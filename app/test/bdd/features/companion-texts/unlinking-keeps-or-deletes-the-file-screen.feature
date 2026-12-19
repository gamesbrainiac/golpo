# Generated copy of features/companion-texts/unlinking-keeps-or-deletes-the-file-screen.feature - do not edit; run tools/bdd/sync-features.sh
@companion-texts @widget
Feature: Unlinking keeps or deletes the file screen
  When the link disappears the player returns to the Cover view.

  @wip
  Scenario: Unlink while the Text tab is open
    Given the player shows the Text tab of "Dracula"
    When the link of "Dracula" is removed
    Then the player shows the Cover view
    And the Text switch is hidden
