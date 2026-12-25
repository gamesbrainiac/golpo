@agent-workflow @tooling @boardy
Feature: One agent per task through the board CLI
  Agents claim work only through boardy. These scenarios run the real boardy CLI against a
  fixture board in a temporary folder (always with --file); they are skipped, visibly, where
  boardy is not installed. The repository's own golpo.board.md is never read or written.

  Scenario: Two agents race
    Given a fixture board with two ready tasks and two registered agents
    When two agents try to claim the same task
    Then exactly one succeeds
    And the other picks a different task

  Scenario: Agent goes quiet
    Given an agent has claimed a task on a fixture board
    When an agent's lease expires without completion
    Then the task shows as stale
    And the task can be reclaimed by another agent

  Scenario: Completion with unmet acceptance
    Given an agent has claimed a task that has an unticked acceptance item
    When an agent tries to complete a task with an unticked acceptance item
    Then completion is refused
