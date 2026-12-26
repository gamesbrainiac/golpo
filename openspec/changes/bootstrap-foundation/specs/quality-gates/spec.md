# Spec Delta

## Purpose

Stops defective, insecure or unspecified changes before they reach the main branch, with the full gate on the developer machine and a small part of it on a hosted service, and protects those checks from being weakened unnoticed.

## ADDED Requirements

### Requirement: Pre-commit gate
A git hook installed by `make setup` SHALL, on commit, scan the staged content for secrets and run no other check: no formatting, analysis or commit-message check runs on commit (owner decision of 2026-12-26; formatting and analysis run in `make check` and on GitHub, commit subjects in the push report). A finding SHALL block the commit and name the rule, file and line without printing the secret. The scan SHALL refuse the commit when its tool is missing or cannot finish, and SHALL say how to allow a false positive and how to skip it once (`git commit --no-verify`). `make setup` SHALL NOT overwrite a pre-commit hook it did not write, nor install under a set `core.hooksPath`: it SHALL say what it found and stop.

#### Scenario: Unformatted file
- **WHEN** a contributor commits a Dart file that is not formatted
- **THEN** the commit is accepted and nothing but the secret scan ran

#### Scenario: Secret in staged content
- **WHEN** staged content contains a string matching an API key pattern
- **THEN** the commit is rejected and the file and line are reported without printing the secret

#### Scenario: Bad commit message
- **WHEN** the commit message is "fixed stuff"
- **THEN** the commit is accepted, since the subject is checked only by the push report

### Requirement: Pre-push gate
On push the hooks SHALL run `make check` for the affected packages and block the push on failure.

#### Scenario: Failing test on push
- **WHEN** a contributor pushes a branch with a failing unit test
- **THEN** the push is blocked and the failing test is named

### Requirement: CI runs the same gates
Every push to main SHALL trigger a GitHub Actions run, in a container with the pinned toolchain (CI runs no docker or podman command and builds no image), of the checks that include no test about BitTorrent, torrent links or debrid providers (format, analysis, traceability, plugin documentation, the plugin SDK and the mock store), and the run SHALL fail if any of them fails. The full `make check` runs on the developer's machine; no hosted service runs a torrent or debrid related test.

#### Scenario: Push with an analysis warning
- **WHEN** a push to main introduces a static analysis warning
- **THEN** the hosted run fails and the warning is shown in the job summary

#### Scenario: Hooks bypassed locally
- **WHEN** a commit made with hooks disabled is pushed to main
- **THEN** the hosted run applies the same format, analysis and traceability checks and fails if they fail

### Requirement: Coverage threshold
`make coverage`, run on the developer machine before a release, SHALL measure line coverage and SHALL fail when coverage of `packages/golpo_core` drops below 85% or coverage of any other package drops below 70%, or when total coverage is more than 1 percentage point below the committed baseline.

#### Scenario: Coverage drop
- **WHEN** a change reduces `golpo_core` coverage to 80%
- **THEN** the coverage check fails and reports the package, its coverage and the threshold

### Requirement: Build verification
Before a push to main, one command (`make build-check`) SHALL build the Android debug APK and, when an iOS-relevant path changed since the last push, the iOS simulator app, and SHALL report a separate result for each platform.

#### Scenario: iOS build break
- **WHEN** a change touching `app/ios` breaks the iOS build
- **THEN** the build check fails and names iOS

#### Scenario: iOS build skipped for unrelated change
- **WHEN** a change touches only documentation
- **THEN** the build check reports the iOS build as skipped

### Requirement: Dependency and licence audit
`make audit` SHALL fail when a dependency has a known vulnerability of high or critical severity or a licence outside the approved list, and SHALL be run on the developer machine before a push to main and before a release.

#### Scenario: Disallowed licence
- **WHEN** a change adds a dependency with a licence not on the approved list
- **THEN** the audit fails and names the package and licence

#### Scenario: New advisory for an existing dependency
- **WHEN** the audit finds a new high severity advisory for an existing dependency
- **THEN** the audit fails and names the dependency and the advisory

### Requirement: Merge conventions
Main SHALL be changed only after the full `make check` passed on the developer machine and the owner gave the word for that push. Every commit subject SHALL follow Conventional Commits, checked by the push report (`make push-report`). A pull request SHALL be merged only as a squash merge, enforced by repository settings applied by script.

#### Scenario: Commit subject not conventional
- **WHEN** a commit to be pushed has the subject "fixed stuff"
- **THEN** the push report fails with an example of a valid subject

#### Scenario: Squash merge only
- **WHEN** the repository settings script runs
- **THEN** only squash merging is enabled and merged branches are deleted

### Requirement: Guardrail files are flagged
Changes to hook configuration, pipeline definitions, analysis options, coverage thresholds, the traceability check and code-owner rules SHALL be flagged by the push report, which is shown to the owner and does not hold up the push. The report SHALL also list deleted tests and new skip markers.

#### Scenario: Agent lowers a threshold
- **WHEN** a commit to be pushed changes a coverage threshold
- **THEN** the push report names the file and does not hold up the push

#### Scenario: Skipped or deleted tests
- **WHEN** a change deletes a test file or adds a skip marker without the `@wip` convention
- **THEN** the check fails and lists the affected tests
