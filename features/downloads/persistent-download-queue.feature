@downloads @domain
Feature: Persistent download queue
  A validated descriptor becomes one persisted entry per title, processed first in, first out.

  @wip @SRD-304
  Scenario: Enqueue persists first
    Given a download manager with a fake transfer engine
    When a descriptor with 12 files is enqueued
    Then the entry and its 12 file rows are stored before the first byte is requested

  @wip @SRD-304
  Scenario: Duplicate enqueue is merged
    Given a download manager with a fake transfer engine
    And the title "Dracula" is queued
    When the title "Dracula" is enqueued again
    Then no second entry is created
    And the user is told "Already in downloads"

  @wip @SRD-304
  Scenario: Order is first in, first out
    Given a download manager with a fake transfer engine
    And the queue is full
    When the titles "Dracula", "Carmilla" and "Emma" are enqueued
    Then they start in the order they were added as slots free

  @wip @SRD-303
  Scenario: Descriptor limits
    Given a download manager with a fake transfer engine
    When a descriptor with 501 files is enqueued
    And a descriptor with a file of 4294967297 bytes is enqueued
    And a descriptor with a total of 21474836481 bytes is enqueued
    Then each descriptor is rejected as "invalid-descriptor"
    And nothing is stored
