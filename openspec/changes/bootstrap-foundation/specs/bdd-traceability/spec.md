# Spec Delta

## Purpose

Makes the OpenSpec scenarios executable: every specified behaviour has a Gherkin scenario, and every Gherkin scenario runs as an automated test.

## ADDED Requirements

### Requirement: Feature files are the executable specification
Behaviour SHALL be described in Gherkin feature files under `features/<capability>/`, each tagged with its capability, and each feature scenario SHALL run as an automated test through `make bdd`.

#### Scenario: Running a feature
- **WHEN** a feature file with one passing scenario exists and `make bdd` runs
- **THEN** the scenario is executed and reported by name as passed

#### Scenario: Undefined step
- **WHEN** a feature scenario uses a step with no step definition
- **THEN** `make bdd` fails and names the feature file, the scenario and the undefined step

### Requirement: Spec to feature traceability
A traceability check SHALL compare the scenarios of every capability in `openspec/specs/` and every capability listed as in progress (one `<change>:<capability>` line in `tools/trace/in-progress.txt`, added by the task that writes its features) with the feature scenarios for that capability, matching by normalised scenario name, and SHALL fail listing each spec scenario with no feature scenario.

#### Scenario: Missing feature scenario
- **WHEN** a spec for capability `app-shell` has a scenario "Switching tabs" and no feature scenario of that name exists under `features/app-shell/`
- **THEN** the check exits non-zero and reports `app-shell: Switching tabs`

#### Scenario: Everything covered
- **WHEN** every spec scenario has a matching feature scenario
- **THEN** the check exits zero and prints the covered count per capability

#### Scenario: Capability not yet enforced
- **WHEN** a capability of an active change is not listed as in progress and has no feature files
- **THEN** the check does not report its scenarios as missing

#### Scenario: Orphan feature scenario
- **WHEN** a feature scenario has no matching spec scenario and is not tagged `@extra`
- **THEN** the check reports it as a warning without failing

### Requirement: Deferred scenarios are explicit
A feature scenario that cannot yet run SHALL be tagged `@wip` with a task id so main stays green, SHALL be skipped by `make bdd`, and SHALL be listed by the traceability check. Scenarios that only run on the host are tagged `@host` and skipped in the container; scenarios needing a device are tagged `@owner-run`. Archived capabilities SHALL have no `@wip` scenarios.

#### Scenario: Work in progress scenario
- **WHEN** a scenario is tagged `@wip @FND-203`
- **THEN** `make bdd` skips it and the traceability report lists it under deferred with that task id

#### Scenario: Host-only scenario in the container
- **WHEN** a scenario tagged `@host` is reached by `make bdd` with `GOLPO_IN_CONTAINER=1`
- **THEN** it is skipped and reported as host-only

#### Scenario: Owner-run scenario
- **WHEN** a scenario is tagged `@owner-run`
- **THEN** `make bdd` skips it and the report lists it as owner-run without failing

#### Scenario: Leftover wip after archive
- **WHEN** a capability's change is archived and one of its scenarios is still tagged `@wip`
- **THEN** the traceability check fails

### Requirement: Red before green
The task workflow SHALL require that the feature scenarios for a task group are committed, tagged `@wip <task-id>`, and observed pending before implementation tasks of that group are marked done; implementation tasks remove the tags they make pass.

#### Scenario: Implementation without features
- **WHEN** an implementation task is submitted for a capability that has no feature files
- **THEN** the traceability check fails and the task cannot pass `make check`

### Requirement: Shared step vocabulary
Step definitions SHALL live in one shared library per layer (domain and widget), and the harness SHALL fail on duplicate or ambiguous step definitions.

#### Scenario: Ambiguous step
- **WHEN** two step definitions match the same step text
- **THEN** `make bdd` fails and names both definitions

### Requirement: Readable BDD report
`make bdd` SHALL produce a machine-readable result file and a summary listing features, scenarios, and failures with the failing step.

#### Scenario: Report after a failure
- **WHEN** one scenario fails
- **THEN** the summary shows the feature, the scenario, the failing step and the assertion message, and the result file is written to the documented path
