@playback-engine @domain
Feature: Queue and auto-play next
  At the end of a book with auto-play on, the next queued book starts, or else the
  next book in the same folder in the folder's display order.

  Scenario: Next book in the folder
    Given a folder with books 1 to 3
    And auto-play is on
    And book 1 is reaching its end
    When book 1 finishes
    Then book 2 starts from its saved position

  Scenario: Queue takes precedence
    Given book "X" is queued
    And a next book exists in the folder
    When the current book finishes
    Then book "X" starts

  Scenario: Folder display order
    Given a folder displayed in manual order as books "C", "A", "B"
    And auto-play is on
    When book "C" finishes
    Then book "A" starts

  Scenario: Auto-play off
    Given auto-play is off
    When a book finishes
    Then playback stops
    And no other book starts

  Scenario: Last book in the folder
    Given the finished book is the last in its folder
    And the queue is empty
    When the current book finishes
    Then playback stops

  Scenario: Queue kept across a restart
    Given books "A", "B" and "C" are queued in that order and "B" is moved to the front
    When the app is restarted
    Then the queue holds "B", "A" and "C" in that order

  Scenario: Deleted book dropped from the restored queue
    Given books "A", "B" and "C" are queued and book "B" is deleted from the library
    When the app is restarted
    Then the queue holds "A" and "C" in that order
