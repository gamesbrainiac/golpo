# Spec Delta

## Purpose

Defines the two build flavours of Golpo, `store` and `open`, built from one codebase: how each identifies itself, what is allowed to differ, what must stay identical for safety, how both can live on one device, and how continuous integration proves the separation.

## ADDED Requirements

### Requirement: Two flavours from one codebase
The project SHALL build exactly two flavours from one codebase and one set of sources: `store` (distributed by the App Store and Google Play) and `open` (distributed directly). Every build command SHALL name the flavour explicitly, and a build without a flavour MUST fail.

#### Scenario: Build with a flavour
- **WHEN** a developer runs the build for the `open` flavour
- **THEN** the app is produced as the open edition with the open identity

#### Scenario: Build without a flavour
- **WHEN** a build is started without naming a flavour
- **THEN** it fails with a message listing the two valid flavours

#### Scenario: Unknown flavour
- **WHEN** a build names a flavour other than `store` or `open`
- **THEN** it fails with a message listing the two valid flavours

### Requirement: Flavour is fixed at build time
The flavour SHALL be one compile-time constant, `GOLPO_FLAVOUR`. It decides how the app is distributed and updated, its identity, its sign-in callback address and whether the bundled plugins are installed at first launch or only offered. It SHALL NOT decide which plugins can be installed. No setting, remote configuration or plugin SHALL be able to change it at run time.

#### Scenario: Flag and flavour agree
- **WHEN** a build sets the store flavour together with a releases repository
- **THEN** the build fails with an error naming the inconsistency

#### Scenario: Nothing remote can flip the flavour
- **WHEN** any remote content or a plugin response asks to enable open-only features in a store build
- **THEN** the app ignores the request and the features remain absent

### Requirement: Side-by-side installation
The two flavours SHALL have different application ids on Android and bundle ids on iOS, formed by adding the suffix `.open` to the store identifier, and different launcher display names (`Golpo` and `Golpo Open`), so both can be installed on one device at the same time.

#### Scenario: Both installed on one device
- **WHEN** the store build and the open build are installed on one device
- **THEN** both appear on the home screen with different names and neither replaces the other

#### Scenario: Identifier check on built packages
- **WHEN** the build check inspects a built open package
- **THEN** its application or bundle id ends in `.open` and the store package's id does not

### Requirement: Distinguishable app icon
The open flavour SHALL use an icon variant with a visible badge, and both icons SHALL be present in the launcher and in system lists at all supported densities. The badge SHALL not rely on colour alone.

#### Scenario: Two icons on one screen
- **WHEN** both apps are on the home screen
- **THEN** the open icon carries a visible shape or text badge that the store icon lacks

#### Scenario: Missing icon variant fails the build
- **WHEN** the open icon set lacks a required density
- **THEN** the build check fails and names the missing size

### Requirement: About states the flavour
Settings, About SHALL state the flavour in words ("Store edition" or "Open edition"), the version and build number, and, in both editions, the line "Plugins can be installed from links." The text SHALL be reachable by screen readers and reflow at 200% text size.

#### Scenario: About in the store edition
- **WHEN** the user opens About in the store build
- **THEN** it shows "Store edition", the version and build number and that plugins can be installed from links, and no mention of open distribution channels

#### Scenario: About in the open edition
- **WHEN** the user opens About in the open build
- **THEN** it shows "Open edition", the version and build number and that plugins can be installed from links

#### Scenario: About at large text
- **WHEN** the system text size is 200%
- **THEN** the About text reflows without truncation and every action stays at least 44 pt tall

### Requirement: Open edition shows its source and update path
In the open edition, About SHALL show where the app was installed from, when the platform reveals it, and how it updates: on Android through the in-app check and the releases page, on iOS through the AltStore source. It SHALL link to the install guide.

#### Scenario: Android sideload
- **WHEN** the open Android app was installed from a downloaded APK
- **THEN** About says it was installed directly and that updates are announced in the app and published on the releases page

#### Scenario: iOS through AltStore
- **WHEN** the open iOS app is opened
- **THEN** About says updates arrive through the AltStore source and shows the source address

#### Scenario: Installer unknown
- **WHEN** the platform does not reveal the installer
- **THEN** About omits the installer line and still shows the update path

### Requirement: Safety behaviour is identical in both flavours
The flavours SHALL NOT differ in the plugin sandbox and its limits, the capability-gated host API, the install sources, the trust levels, the consent screen, the unverified warning with its risk tick, the update rules, revocation, or the host-owned confirmation before any credit spend. The one difference in installing SHALL be that the open flavour installs the bundled first-party plugins at first launch without a consent screen, and the store flavour installs each only after one. Parity SHALL be tested by running the safety tests with each flavour's defines.

#### Scenario: Unverified warning in the open edition
- **WHEN** an unsigned plugin is installed in the open build
- **THEN** the full unverified warning and risk tick are required

#### Scenario: Spending confirmation in both flavours
- **WHEN** a plugin requests a credit spend in either flavour
- **THEN** the host-owned confirmation sheet is shown and no setting skips it

#### Scenario: Parity test
- **WHEN** the safety scenarios run against both flavours
- **THEN** each produces the same observable result in both, installs from a file, a link, a repository and a manifest included

### Requirement: Data is not shared between flavours
Each flavour SHALL keep its own library, settings, plugins, plugin secrets and downloads in its own sandbox. Neither flavour SHALL read or write the other's data, and the app SHALL say so where backup and restore are explained.

#### Scenario: Opening the second flavour
- **WHEN** the user installs the open build on a device that has the store build
- **THEN** the open build starts with an empty library and settings

#### Scenario: No cross-reads
- **WHEN** both flavours are installed
- **THEN** neither requests access to the other's storage or secure storage

### Requirement: Library backup is the migration path
The user SHALL be able to move a library between flavours by exporting a library backup in one and importing it in the other. The backup SHALL carry library metadata, progress, bookmarks and settings but never plugin secrets, sign-in tokens or content keys, and import SHALL work across flavours.

#### Scenario: Move from store to open
- **WHEN** the user exports a backup in the store build and imports it in the open build
- **THEN** the library, progress and bookmarks appear in the open build

#### Scenario: Secrets are not exported
- **WHEN** a backup is inspected
- **THEN** it contains no plugin secrets, tokens or content keys, and plugins that need sign-in ask the user to sign in again

#### Scenario: Backup from a newer version
- **WHEN** a backup made by a newer app version is imported
- **THEN** the import is refused with a message to update the app

### Requirement: Both flavours are built and tested before a push
Before a push to main, the build check (`make build-check`) SHALL build both flavours (iOS only when an iOS-relevant path changed) and run the scenarios that depend on the flavour in both (`make flavour-parity`), on the developer machine, and a failure in either flavour SHALL fail the check.

#### Scenario: Both flavours before a push
- **WHEN** the build check runs on a change to be pushed
- **THEN** it reports a separate result for the store and the open Android build and test runs

#### Scenario: Break only in open
- **WHEN** a change breaks only the open flavour
- **THEN** the build check fails and names the open flavour

### Requirement: Guard test separates the flavours
A guard test SHALL inspect built artefacts and prove that store builds contain none of the open-only code and text (the in-app updater, the installer lookup, the releases page and AltStore text), that open builds contain all of it, and that BOTH contain the plugin install routes together with the unverified warning and its risk tick. The test SHALL run in the build check before a push and in the release run.

#### Scenario: Store build is clean
- **WHEN** the guard test scans the store artefact
- **THEN** it finds none of the open-only symbols and passes

#### Scenario: Open build has the features
- **WHEN** the guard test scans the open artefact
- **THEN** it finds all the open-only symbols and passes

#### Scenario: Leak is detected
- **WHEN** a change makes open-only code reachable from the store flavour
- **THEN** the guard test fails and names the symbol

### Requirement: Store flavour never references open channels
The store flavour SHALL NOT contain or contact the releases repository, the AltStore source address, direct download links, or text that tells users how to install outside the store.

#### Scenario: No channel strings in the store artefact
- **WHEN** the store artefact is scanned for the releases repository address and the AltStore source address
- **THEN** neither is present

#### Scenario: No requests from the store build
- **WHEN** the store build runs its full journey tests
- **THEN** no request is made to the releases repository

### Requirement: Flavours are documented
The repository SHALL document the two flavours, the build commands for each and the migration path in `docs/flavours.md`, and every command in the document SHALL run as written.

#### Scenario: Documented commands run
- **WHEN** the documented commands are executed in a clean checkout
- **THEN** each succeeds and produces the artefact the document names
