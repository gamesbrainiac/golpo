@bookmarks @widget
Feature: Edit and delete bookmarks
  The user changes the note of any bookmark and deletes a bookmark with an undo
  for 5 seconds.

  @wip @PLY-505
  Scenario: Edit note
    When the user changes a note to "Revisit"
    Then the list shows "Revisit"

  @wip @PLY-505
  Scenario: Delete with undo
    When the user deletes a bookmark and taps undo within 5 seconds
    Then the bookmark is restored
