@downloads @domain
Feature: Concurrency limit
  At most two titles run at once and the files of a title transfer one at a time.

  @wip @SRD-304
  Scenario: Slots are bounded
    Given a download manager with a fake transfer engine
    When 5 titles are enqueued
    Then 2 titles are active and 3 titles are queued

  @wip @SRD-304
  Scenario: Files in order
    Given a download manager with a fake transfer engine
    When a title with 12 files is enqueued and started
    Then file 2 starts only after file 1 is complete

  @wip @SRD-304
  Scenario: Slot frees on completion
    Given a download manager with a fake transfer engine
    And 2 titles are active and 3 titles are queued
    When an active title finishes
    Then the oldest queued title starts

  @wip @SRD-304
  Scenario: Paused titles do not hold slots
    Given a download manager with a fake transfer engine
    And 2 titles are active and 3 titles are queued
    When an active title is paused
    Then its slot is given to the next waiting title
