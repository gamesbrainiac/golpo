# Spec Delta

## Purpose

Gives people, agents and CI one reproducible toolchain and one command surface, so a change that passes locally passes everywhere.

## ADDED Requirements

### Requirement: Single command surface
The repository SHALL expose every routine developer action through named `make` targets: `setup`, `format`, `analyze`, `test`, `bdd`, `check`, `build-android-store`, `build-android-open`, `build-ios-store`, `build-ios-open`, `run`, and `container-*` equivalents. `make help` SHALL list each target with a one-line description.

#### Scenario: Listing targets
- **WHEN** a contributor runs `make help` in a fresh clone
- **THEN** every target named above is listed with a description

#### Scenario: Check aggregates the gates
- **WHEN** a contributor runs `make check`
- **THEN** formatting, static analysis, unit tests, BDD tests and the traceability check all run
- **AND** the command exits non-zero if any of them fails

### Requirement: Pinned toolchain
The Flutter SDK, Dart SDK, Android SDK components, Node and tool versions SHALL be pinned in version-controlled files, and `make setup` SHALL fail with a message naming the expected and found version when a local tool does not match.

#### Scenario: Version mismatch
- **WHEN** `make setup` runs with a Flutter version different from the pinned one
- **THEN** it exits non-zero and prints the pinned version, the found version and how to switch

### Requirement: Podman dev container
The repository SHALL provide a container image definition, built and run with podman only, that contains the pinned toolchain needed to format, analyze, test and build the Android app without any host tool other than podman and make.

#### Scenario: Containerised check on a clean host
- **WHEN** a contributor with only podman and make installed runs `make container-check`
- **THEN** the image is built if absent and `make check` runs inside it against the working tree
- **AND** the exit code of the inner command is returned

#### Scenario: Docker is never invoked
- **WHEN** any make target or script in the repository runs
- **THEN** no `docker` command is executed

#### Scenario: Rootless and offline-tolerant
- **WHEN** the image already exists and the host has no network
- **THEN** `make container-check` still runs using cached dependencies inside the image

### Requirement: Android build in container
The container SHALL be able to produce a debug Android APK from the working tree.

#### Scenario: Building the APK
- **WHEN** `make container-build-android` completes successfully
- **THEN** a debug APK exists at the documented output path

### Requirement: iOS build on macOS host
The repository SHALL document and script the iOS simulator build for a macOS host with Xcode, outside containers.

#### Scenario: Building for the simulator
- **WHEN** `make build-ios-store` runs on a macOS host with the pinned Xcode
- **THEN** an unsigned simulator build of the app is produced

#### Scenario: Non-macOS host
- **WHEN** `make build-ios-store` runs on Linux
- **THEN** it exits non-zero with a message that iOS builds need macOS

### Requirement: Onboarding documentation
The repository SHALL contain a README that takes a new contributor from clone to a passing `make check` and a running app, and the documented commands SHALL be the same ones the gates run.

#### Scenario: Following the README
- **WHEN** a contributor runs the README's setup commands in order on a supported host
- **THEN** `make check` passes without undocumented steps
