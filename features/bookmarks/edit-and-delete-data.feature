@bookmarks @domain
Feature: Bookmark notes and cascade
  Adding a note to an automatic bookmark makes it a manual one that is no longer
  pruned, and deleting a book removes its bookmarks.

  Scenario: Convert an automatic bookmark
    Given an automatic bookmark
    When the user adds a note to it
    Then it becomes a manual bookmark and is no longer pruned

  Scenario: Book deleted
    Given a book with bookmarks
    When the book is deleted from the library
    Then its bookmarks no longer exist
