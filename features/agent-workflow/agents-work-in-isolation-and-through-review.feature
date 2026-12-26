@agent-workflow @tooling
Feature: Agents work in isolation and through review
  Agents work on their own branch, run the gates before completing and route guardrail or
  security-critical work to review.

  # Owner decision of 2026-12-25: a documentation-only change runs `make check-docs` instead of
  # `make check`, and gate failures outside the touched files are judged by a rerun of that test alone.
  @wip @FND-608 @owner-decision
  Scenario: Gates fail
    When the final `make check` fails in a file the agent touched
    Then the agent does not complete the task and logs the failing gate

  @wip @FND-608 @owner-decision
  Scenario: Failure outside the touched files
    When the final `make check` fails in a test in a file the agent did not touch
    Then the agent reruns that test file alone and, when it passes, counts the gate as green and reports both results

  @wip @FND-608 @owner-decision
  Scenario: Documentation-only change
    When a change touches only README.md and Markdown under `docs/`
    Then the agent runs `make check-docs` in place of `make check`

  @wip @FND-608
  Scenario: Security-critical task
    When an agent finishes a task tagged security
    Then the task moves to review and is completed only after a reviewer agent on the opus tier or a human approves
