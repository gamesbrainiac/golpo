# Generated copy of features/bookmarks/edit-and-delete.feature - do not edit; run tools/bdd/sync-features.sh
@bookmarks @widget
Feature: Edit and delete bookmarks
  The user changes the note of any bookmark and deletes a bookmark with an undo
  for 5 seconds.

  @wip
  Scenario: Edit note
    When the user changes a note to "Revisit"
    Then the list shows "Revisit"

  @wip
  Scenario: Delete with undo
    When the user deletes a bookmark and taps undo within 5 seconds
    Then the bookmark is restored
