@downloads @domain
Feature: Storage checks
  Free space is checked before an entry and before each file, with a 10 percent margin.

  Scenario: Not enough space to start
    Given a download manager with a fake transfer engine
    And the device has 1 GB free
    When a 2 GB book is enqueued
    Then it is not started
    And it shows "Needs 2.2 GB, 1 GB free" with the action "Manage storage"

  Scenario: Space runs out mid-file
    Given a download manager with a fake transfer engine
    And a file is transferring
    When a write fails because the disk is full
    Then the entry pauses with the storage message
    And the partial data is kept

  Scenario: Space freed
    Given a download manager with a fake transfer engine
    And an entry paused for storage
    When the user frees space and returns to the app
    Then the entry resumes automatically

  @SRD-341
  Scenario: Space freed without leaving the app
    Given a download manager with a fake transfer engine
    And an entry paused for storage
    When space is freed while the app stays open and storage is checked again
    Then the entry resumes automatically
