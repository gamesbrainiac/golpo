# Spec Delta

## Purpose

Defines how implementation tasks flow from OpenSpec to AI agents through the kanban board, how the cheapest adequate model is chosen for each task, and how agents keep token use low without lowering quality.

## ADDED Requirements

### Requirement: Board mirrors OpenSpec tasks
A sync command SHALL create one board task in `golpo.board.md` for every task in every active change's `tasks.md`, with a stable id derived from the change and task number, its group set to the change name, its dependencies, its model tier as a tag, and its verification as acceptance items. Re-running the sync SHALL NOT duplicate tasks or reset the state of existing ones.

#### Scenario: First sync
- **WHEN** the sync runs for a change with 12 tasks and an empty board
- **THEN** the board contains 12 tasks whose ids, titles, dependencies and acceptance items match `tasks.md`
- **AND** `boardy validate` reports no errors

#### Scenario: Idempotent sync
- **WHEN** the sync runs again after two tasks were completed on the board
- **THEN** no task is duplicated and the two tasks remain done

#### Scenario: Task added later
- **WHEN** a task is appended to `tasks.md` and the sync runs
- **THEN** exactly one new board task is created

#### Scenario: Unknown dependency
- **WHEN** a task names a dependency that does not exist in any change
- **THEN** the sync fails and names the task and the unknown dependency

### Requirement: Completion flows back to OpenSpec
When a board task is done, the sync SHALL tick the matching checkbox in `tasks.md`; it SHALL never untick a checkbox.

#### Scenario: Task completed on the board
- **WHEN** board task FND-203 is done and the sync runs
- **THEN** task 2.3 in `bootstrap-foundation/tasks.md` is checked

### Requirement: Readiness follows dependencies
A task SHALL be offered to agents only when all its dependencies are done, and the sync SHALL move newly unblocked tasks from backlog to ready.

#### Scenario: Unblocking
- **WHEN** the last dependency of a backlog task is completed and the sync runs
- **THEN** that task is in the ready column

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

### Requirement: Model routing by task difficulty
Every task SHALL carry a model tier (haiku, sonnet or opus) and the orchestrator SHALL start each task's agent on that tier. Security-critical and concurrency-heavy tasks SHALL be opus; mechanical tasks SHALL be haiku. A task that fails its gates twice on a lower tier SHALL be retried once on the next tier up and the escalation SHALL be logged on the task.

#### Scenario: Mechanical task
- **WHEN** the orchestrator starts a task tagged `model:haiku`
- **THEN** the agent runs on the haiku tier and is registered on the board with that model

#### Scenario: Escalation after repeated failure
- **WHEN** a haiku task fails its final `make check` in two agent runs
- **THEN** it is released and restarted on sonnet, with a log entry stating the escalation and reason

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

### Requirement: Jev for cheap judgments
The repository SHALL provide a helper that asks TypeSafe's Jev model typed questions, and agents SHALL use it instead of LLM reasoning to select relevant files or log lines, to classify a failed check, and to pre-screen a diff against acceptance items. Decisions SHALL be made in code from Jev's answers; a failed Jev call SHALL be reported as an error, never treated as an answer.

#### Scenario: Log triage
- **WHEN** a check fails with a 2,000 line log and the agent asks the helper which lines explain the failure
- **THEN** the helper returns the ranked relevant lines and the failure class with probabilities, and the agent reads only those lines

#### Scenario: Unsettled answer
- **WHEN** Jev's probability for a yes/no judgment falls between 0.3 and 0.7
- **THEN** the helper reports the judgment as unsettled and the agent falls back to reading the source material itself

#### Scenario: Jev unavailable
- **WHEN** the API key is missing or the call fails
- **THEN** the helper exits with a distinct error code and the agent proceeds without it, logging that it did

#### Scenario: No secrets or personal data sent
- **WHEN** the helper is given input containing a detected secret
- **THEN** it refuses to send the request and reports the reason

### Requirement: Token accounting
The orchestrator SHALL record each agent's token use on the board after the agent finishes and SHALL produce a per-change summary of tokens by model tier.

#### Scenario: Recording usage
- **WHEN** an agent finishes a task having used 48,000 tokens
- **THEN** the board's agent roster shows that usage added to the agent's total

### Requirement: Agent briefing is short and standard
The repository SHALL contain one agent guide that states the loop, the scope rules, the commands and the report format, and each agent SHALL be briefed with a pointer to that guide plus its task id rather than a restatement, and SHALL report in at most 150 words.

#### Scenario: Briefing an agent
- **WHEN** the orchestrator starts an agent for task LIB-104
- **THEN** the brief contains the task id, the board file, the model tier and the guide path, and no copy of the guide's content
