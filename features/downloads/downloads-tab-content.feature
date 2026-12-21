@downloads @widget
Feature: Downloads tab content
  The tab shows Active, Waiting, Needs attention and Finished sections and a storage footer.

  @wip @SRD-319
  Scenario: Active entry details
    Given the Downloads tab shows "Dracula" at 42 percent of 300 MB with a steady rate
    When the Downloads tab is displayed
    Then the row shows a progress bar, "126 MB of 300 MB" and "12 min left"

  @wip @SRD-319
  Scenario: Time left is not guessed early
    Given the Downloads tab shows "Dracula" with less than 10 seconds of transfer measured
    When the Downloads tab is displayed
    Then the row shows "Calculating" instead of a time

  @wip @SRD-319
  Scenario: Finished history
    Given a book is added to the library
    When the Downloads tab is displayed
    Then the book is in Finished with "Added to library"
    And it can be removed from the list without deleting the book

  @wip @SRD-319
  Scenario: Empty tab
    Given nothing has been downloaded
    When the Downloads tab is displayed
    Then the empty state explains how to find books in Search

  @wip @SRD-319
  Scenario: Progress updates are throttled
    Given bytes arrive continuously for "Dracula"
    When the Downloads tab is displayed
    Then the visible progress updates at most 2 times per second
