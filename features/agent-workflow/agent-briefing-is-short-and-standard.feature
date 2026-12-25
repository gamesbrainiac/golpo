@agent-workflow @tooling
Feature: Agent briefing is short and standard
  The brief points at the one agent guide instead of restating it.

  # Owner-set practice of 2026-12-25 is a report of at most 170 words (docs/agent-brief-common.md); the
  # requirement text says 150. The scenario itself does not state a number.
  @wip @FND-605
  Scenario: Briefing an agent
    When the orchestrator starts an agent for task LIB-104
    Then the brief contains the task id, the board file, the model tier and the guide path, and no copy of the guide's content
