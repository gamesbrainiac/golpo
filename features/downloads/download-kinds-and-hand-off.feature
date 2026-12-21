@downloads @domain
Feature: Download kinds and hand-off
  Each entry has a kind and a book id assigned at enqueue; the hand-off handler of its kind receives the finished files.

  @wip @SRD-314
  Scenario: Book id assigned at enqueue
    Given a download manager with a fake transfer engine
    And an audiobook is enqueued
    And the audiobook is played from its first file
    And a position is saved while downloading
    When the download is handed off to the library
    Then the library book has the book id assigned at enqueue
    And the saved position is kept
