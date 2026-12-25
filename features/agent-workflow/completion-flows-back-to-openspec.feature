@agent-workflow @tooling
Feature: Completion flows back to OpenSpec
  A done board task ticks its checkbox in tasks.md; the sync never unticks one.

  @wip @FND-604
  Scenario: Task completed on the board
    When board task FND-203 is done and the sync runs
    Then task 2.3 in `bootstrap-foundation/tasks.md` is checked
