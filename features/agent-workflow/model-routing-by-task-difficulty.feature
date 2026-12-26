@agent-workflow @tooling
Feature: Model routing by task difficulty
  Every task carries a model tier and the orchestrator starts its agent on that tier.

  @wip @FND-607
  Scenario: Mechanical task
    When the orchestrator starts a task tagged `model:haiku`
    Then the agent runs on the haiku tier and is registered on the board with that model

  # Owner decision of 2026-12-25: task agents run exactly one final gate, with no baseline gate,
  # so "fails make check on two attempts" does not match how agents are run today.
  @wip @FND-608 @owner-decision
  Scenario: Escalation after repeated failure
    When a haiku task fails its final `make check` in two agent runs
    Then it is released and restarted on sonnet, with a log entry stating the escalation and reason
