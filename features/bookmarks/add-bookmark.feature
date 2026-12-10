@bookmarks @domain
Feature: Add a bookmark
  The user saves the current position of the playing book with an optional note,
  and a second bookmark at the same second is not created.

  @wip @PLY-502
  Scenario: Add without note
    Given a book is at 1:02:10 in chapter 5
    When the user taps add bookmark
    Then a bookmark at 1:02:10 is saved and a confirmation appears

  @wip @PLY-502
  Scenario: Add with note
    When the user adds a bookmark with the note "Great quote"
    Then the bookmark is saved with that note

  @wip @PLY-502
  Scenario: Duplicate position
    Given a manual bookmark exists at 1:02:10
    When the user adds another at the same second
    Then no duplicate is created and the existing one is shown
