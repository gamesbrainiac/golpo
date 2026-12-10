# Generated copy of features/bookmarks/bookmark-list.feature - do not edit; run tools/bdd/sync-features.sh
@bookmarks @widget
Feature: Bookmark list and jump
  The bookmark sheet separates manual from automatic bookmarks, explains how to
  add one when empty, is readable by a screen reader and jumps on tap.

  @wip
  Scenario: Show the list
    Given a book with two manual and three automatic bookmarks
    When the user opens bookmarks
    Then both groups are shown with their items

  @wip
  Scenario: Empty state
    Given a book without bookmarks
    When the user opens bookmarks
    Then an empty state explains how to add one

  @wip
  Scenario: Accessible rows
    Given a screen reader is on
    When a row is focused
    Then it reads the note, chapter and time, with at least 44 point targets

  @wip
  Scenario: Jump while playing
    Given a book is playing
    When the user taps a bookmark at 20:00
    Then playback continues from 20:00

  @wip
  Scenario: Bookmark beyond the book
    Given a bookmark beyond the current book duration after a file change
    When the user taps it
    Then the position is clamped to the end and the user is told
