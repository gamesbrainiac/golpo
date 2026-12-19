# Generated copy of features/book-acquisition/book-detail-content.feature - do not edit; run tools/bdd/sync-features.sh
@book-acquisition @widget
Feature: Book detail content
  The detail screen of a plugin result shows every field the plugin supplies and
  leaves out the ones it does not.

  @wip
  Scenario: Full detail
    Given the book detail screen of "Dracula" from "Mock Store" is open with a narrator "Alex Clarke", 24 chapters, a description and a length of 12 hours
    Then the screen shows the cover, "Dracula", "Bram Stoker", "Alex Clarke", "12 h", the chapters, the description and the primary action "Use 1 credit"

  @wip
  Scenario: Optional fields absent
    Given the book detail screen of "Bare Tale" from "Mock Store" is open with no narrator, no chapters and no description
    Then the narrator, chapters and description areas are not rendered
    And the screen has no empty heading

  @wip
  Scenario: Chapters are bounded
    Given the book detail screen of "War and Peace" from "Mock Store" is open with 400 chapters, one titled "<b>Book One</b>"
    Then the chapter list shows the first 10 chapters and the control "Show all chapters"
    And the chapter title "<b>Book One</b>" is displayed as plain text

  @wip
  Scenario: Large text
    Given a phone 320 points wide at 200% text scale
    And the book detail screen of "Dracula" from "Mock Store" is open with a narrator "Alex Clarke", 24 chapters, a description and a length of 12 hours
    Then all content reflows without clipping
    And every action is reachable by scrolling
