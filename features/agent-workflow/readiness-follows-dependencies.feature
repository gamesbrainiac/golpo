@agent-workflow @tooling
Feature: Readiness follows dependencies
  A task is offered to agents only when all its dependencies are done.

  @wip @FND-604
  Scenario: Unblocking
    When the last dependency of a backlog task is completed and the sync runs
    Then that task is in the ready column
