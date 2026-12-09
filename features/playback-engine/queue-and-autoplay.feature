@playback-engine @domain
Feature: Queue and auto-play next
  At the end of a book with auto-play on, the next queued book starts, or else the
  next book in the same folder in the folder's display order.

  @wip @PLY-110
  Scenario: Next book in the folder
    Given a folder with books 1 to 3
    And auto-play is on
    And book 1 is reaching its end
    When book 1 finishes
    Then book 2 starts from its saved position

  @wip @PLY-110
  Scenario: Queue takes precedence
    Given book "X" is queued
    And a next book exists in the folder
    When the current book finishes
    Then book "X" starts

  @wip @PLY-110
  Scenario: Folder display order
    Given a folder displayed in manual order as books "C", "A", "B"
    And auto-play is on
    When book "C" finishes
    Then book "A" starts

  @wip @PLY-110
  Scenario: Auto-play off
    Given auto-play is off
    When a book finishes
    Then playback stops
    And no other book starts

  @wip @PLY-110
  Scenario: Last book in the folder
    Given the finished book is the last in its folder
    And the queue is empty
    When the current book finishes
    Then playback stops
