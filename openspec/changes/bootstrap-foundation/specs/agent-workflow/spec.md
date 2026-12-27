# Spec Delta

## Purpose

Defines how AI agents take work from the kanban board, work in isolation, pass the gates and report. The lead keeps the board and `tasks.md` in step and chooses each task's model by hand (owner decision of 2026-12-27: no board sync, no orchestrator helper, no Jev helper).

## ADDED Requirements

### Requirement: One agent per task through the board CLI
Agents SHALL obtain work only by claiming a ready task through the board CLI, SHALL extend their lease while working, SHALL log milestones, and SHALL tick acceptance items before completing. The board file SHALL NOT be edited by hand while agents run.

#### Scenario: Two agents race
- **WHEN** two agents try to claim the same task
- **THEN** exactly one succeeds and the other picks a different task

#### Scenario: Agent goes quiet
- **WHEN** an agent's lease expires without completion
- **THEN** the task shows as stale and can be reclaimed by another agent

#### Scenario: Completion with unmet acceptance
- **WHEN** an agent tries to complete a task with an unticked acceptance item
- **THEN** completion is refused

### Requirement: Agents work in isolation and through review
Each agent SHALL work on its own branch or worktree, SHALL change only files within its task's scope, SHALL run exactly one final gate, `make check`, after merging main and before completing, with no baseline gate before its change, and SHALL send the task to review rather than done when it touches guardrail files or security-critical code. A change that touches only README.md and Markdown under `docs/` SHALL run `make check-docs` in place of `make check`.

#### Scenario: Gates fail
- **WHEN** the final `make check` fails in a file the agent touched
- **THEN** the agent does not complete the task and logs the failing gate

#### Scenario: Failure outside the touched files
- **WHEN** the final `make check` fails in a test in a file the agent did not touch
- **THEN** the agent reruns that test file alone and, when it passes, counts the gate as green and reports both results

#### Scenario: Documentation-only change
- **WHEN** a change touches only README.md and Markdown under `docs/`
- **THEN** the agent runs `make check-docs` in place of `make check`

#### Scenario: Security-critical task
- **WHEN** an agent finishes a task tagged security
- **THEN** the task moves to review and is completed only after a reviewer agent on the opus tier or a human approves

### Requirement: Agent briefing is short and standard
The repository SHALL contain one agent guide that states the loop, the scope rules, the commands and the report format, and each agent SHALL be briefed with a pointer to that guide plus its task id rather than a restatement, and SHALL report in at most 150 words.

#### Scenario: Briefing an agent
- **WHEN** the orchestrator starts an agent for task LIB-104
- **THEN** the brief contains the task id, the board file, the model tier and the guide path, and no copy of the guide's content
