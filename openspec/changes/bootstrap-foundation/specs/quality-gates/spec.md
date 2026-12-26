# Spec Delta

## Purpose

Stops defective, insecure or unspecified changes before they reach the main branch, with the same checks locally and in CI, and protects those checks from being weakened unnoticed.

## ADDED Requirements

### Requirement: Pre-commit gate
Git hooks installed by `make setup` SHALL, on commit, check formatting, run static analysis on changed packages, scan staged content for secrets and validate the commit message against Conventional Commits. A failing hook SHALL block the commit and name the failing check.

#### Scenario: Unformatted file
- **WHEN** a contributor commits a Dart file that is not formatted
- **THEN** the commit is rejected and the message names the file and the command that fixes it

#### Scenario: Secret in staged content
- **WHEN** staged content contains a string matching an API key pattern
- **THEN** the commit is rejected and the file and line are reported without printing the secret

#### Scenario: Bad commit message
- **WHEN** the commit message is "fixed stuff"
- **THEN** the commit is rejected with an example of a valid message

### Requirement: Pre-push gate
On push the hooks SHALL run `make check` for the affected packages and block the push on failure.

#### Scenario: Failing test on push
- **WHEN** a contributor pushes a branch with a failing unit test
- **THEN** the push is blocked and the failing test is named

### Requirement: CI runs the same gates
Every push to main SHALL trigger a GitHub Actions run, in a container with the pinned toolchain (CI runs no docker or podman command and builds no image), of the checks that include no test about BitTorrent, torrent links or debrid providers (format, analysis, traceability, plugin documentation, the plugin SDK and the mock store), and the run SHALL fail if any of them fails. The full `make check` runs on the developer's machine; no hosted service runs a torrent or debrid related test.

#### Scenario: Pull request with analysis warning
- **WHEN** a pull request introduces a static analysis warning
- **THEN** the pipeline fails and the warning is shown in the job summary

#### Scenario: Hooks bypassed locally
- **WHEN** a commit made with hooks disabled is pushed in a pull request
- **THEN** the pipeline applies the same checks and fails if they fail

### Requirement: Coverage threshold
The pipeline SHALL measure line coverage and SHALL fail when coverage of `packages/golpo_core` drops below 85% or coverage of any other package drops below 70%, or when a pull request lowers total coverage by more than 1 percentage point.

#### Scenario: Coverage drop
- **WHEN** a pull request reduces `golpo_core` coverage to 80%
- **THEN** the pipeline fails and reports the package, its coverage and the threshold

### Requirement: Build verification
The pipeline SHALL build the Android debug APK in CircleCI's Linux container for every pull request, and the iOS simulator app on CircleCI's macOS executor on pushes to main and on pull requests touching iOS-relevant paths, and SHALL store both as artifacts on main.

#### Scenario: iOS build break
- **WHEN** a pull request touching `app/ios` breaks the iOS build
- **THEN** the iOS job fails

#### Scenario: iOS job skipped for unrelated change
- **WHEN** a pull request changes only documentation
- **THEN** the iOS job is skipped

### Requirement: Dependency and licence audit
The pipeline SHALL fail when a dependency has a known vulnerability of high or critical severity or a licence outside the approved list, and SHALL run the audit on a weekly schedule (a CircleCI scheduled pipeline) as well as on pull requests.

#### Scenario: Disallowed licence
- **WHEN** a pull request adds a dependency with a licence not on the approved list
- **THEN** the pipeline fails and names the package and licence

#### Scenario: New advisory on main
- **WHEN** the weekly audit finds a new high severity advisory for an existing dependency
- **THEN** the scheduled run fails and opens or updates a tracking issue

### Requirement: Merge conventions
Because branch protection is unavailable on the owner's plan, main SHALL be changed only by squash-merged pull requests with a Conventional Commit title, enforced by repository settings applied by script and by checks; the owner merges only when checks are green, and direct pushes to main SHALL be reported.

#### Scenario: Pull request title not conventional
- **WHEN** a pull request is titled "fixed stuff"
- **THEN** the title check fails with an example of a valid title

#### Scenario: Squash merge only
- **WHEN** the repository settings script runs
- **THEN** only squash merging is enabled and merged branches are deleted

#### Scenario: Direct push to main is reported
- **WHEN** a commit that belongs to no merged pull request is pushed to main
- **THEN** the main pipeline opens an issue naming the commit

### Requirement: Guardrail files are flagged
Changes to hook configuration, pipeline definitions, analysis options, coverage thresholds, the traceability check and code-owner rules SHALL be flagged by a check that fails until the owner account labels the pull request `guardrail-ack`.

#### Scenario: Agent lowers a threshold
- **WHEN** a pull request authored by an agent changes a coverage threshold
- **THEN** the guardrail check fails until the owner account applies the `guardrail-ack` label

#### Scenario: Skipped or deleted tests
- **WHEN** a pull request deletes a test file or adds a skip marker without the `@wip` convention
- **THEN** the pipeline fails and lists the affected tests

### Requirement: Change size limit
The pipeline SHALL warn when a pull request changes more than 400 lines outside generated files and SHALL fail above 1000 lines unless it carries an override label applied by the owner account.

#### Scenario: Oversized pull request
- **WHEN** a pull request changes 1200 non-generated lines without the override label
- **THEN** the pipeline fails with the line count and the limit

### Requirement: Fast feedback
The pull request pipeline's required checks, excluding the iOS build, SHALL complete within 10 minutes for a typical change by caching dependencies and running independent jobs in parallel.

#### Scenario: Cached run
- **WHEN** a pull request changes one Dart file and caches are warm
- **THEN** the required non-iOS checks complete in under 10 minutes
