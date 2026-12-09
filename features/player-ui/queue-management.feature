@player-ui @widget
Feature: Queue management
  Books are added to the queue from library rows and the player, then viewed, reordered and cleared.

  @wip @PLY-311
  Scenario: Add to queue
    When the user chooses "Add to queue" on a library row
    Then the book appears at the end of the queue

  @wip @PLY-311
  Scenario: Reorder without drag
    Given a screen reader is on and the queue holds three books
    When the user opens the item actions
    Then "Move up" and "Move down" are available

  @wip @PLY-311
  Scenario: Clear the queue
    When the user taps clear and confirms
    Then the queue is empty
