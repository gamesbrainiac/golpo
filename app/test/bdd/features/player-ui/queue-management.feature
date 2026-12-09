# Generated copy of features/player-ui/queue-management.feature - do not edit; run tools/bdd/sync-features.sh
@player-ui @widget
Feature: Queue management
  Books are added to the queue from library rows and the player, then viewed, reordered and cleared.

  @wip
  Scenario: Add to queue
    When the user chooses "Add to queue" on a library row
    Then the book appears at the end of the queue

  @wip
  Scenario: Reorder without drag
    Given a screen reader is on and the queue holds three books
    When the user opens the item actions
    Then "Move up" and "Move down" are available

  @wip
  Scenario: Clear the queue
    When the user taps clear and confirms
    Then the queue is empty
