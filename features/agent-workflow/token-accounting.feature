@agent-workflow @tooling
Feature: Token accounting
  The orchestrator records each agent's token use on the board.

  @wip @FND-607
  Scenario: Recording usage
    When an agent finishes a task having used 48,000 tokens
    Then the board's agent roster shows that usage added to the agent's total
