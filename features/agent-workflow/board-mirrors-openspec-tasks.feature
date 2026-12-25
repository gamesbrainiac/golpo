@agent-workflow @tooling
Feature: Board mirrors OpenSpec tasks
  The sync creates one board task per OpenSpec task and never duplicates or resets them.
  Every scenario works on a fixture board and fixture tasks.md in a temporary folder.

  @wip @FND-603
  Scenario: First sync
    When the sync runs for a change with 12 tasks and an empty board
    Then the board contains 12 tasks whose ids, titles, dependencies and acceptance items match `tasks.md`
    And `boardy validate` reports no errors

  @wip @FND-603
  Scenario: Idempotent sync
    When the sync runs again after two tasks were completed on the board
    Then no task is duplicated and the two tasks remain done

  @wip @FND-603
  Scenario: Task added later
    When a task is appended to `tasks.md` and the sync runs
    Then exactly one new board task is created

  @wip @FND-603
  Scenario: Unknown dependency
    When a task names a dependency that does not exist in any change
    Then the sync fails and names the task and the unknown dependency
