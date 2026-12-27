# Spec Delta

## MODIFIED Requirements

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

#### Scenario: Sign-in callback follows the flavour
- **WHEN** a plugin installed in the store build reads its sign-in callback address
- **THEN** the address uses the scheme `golpo-plugin`, which is the only plugin scheme the store build registers with the system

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

### Requirement: Safety behaviour is identical in both flavours
The flavours SHALL NOT differ in the plugin sandbox and its limits, the capability-gated host API, the install sources, the trust levels, the consent screen, the unverified warning with its risk tick, the update rules, revocation, or the host-owned confirmation before any credit spend. The one difference in installing SHALL be that the open flavour installs the bundled first-party plugins at first launch without a consent screen, and the store flavour installs each only after one. Parity SHALL be tested by running the safety tests with each flavour's defines.

#### Scenario: Unverified warning in both editions
- **WHEN** an unsigned plugin is installed in either build
- **THEN** the full unverified warning and risk tick are required

#### Scenario: Spending confirmation in both flavours
- **WHEN** a plugin requests a credit spend in either flavour
- **THEN** the host-owned confirmation sheet is shown and no setting skips it

#### Scenario: Parity test
- **WHEN** the safety scenarios run against both flavours
- **THEN** each produces the same observable result in both, installs from a file, a link, a repository and a manifest included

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

#### Scenario: Unverified warning missing from a build
- **WHEN** either artefact has the plugin install routes but not the unverified warning
- **THEN** the guard test fails and names the missing text
