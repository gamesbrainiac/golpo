# Spec Delta

## Purpose

Defines how the open flavour reaches Android users: signed APKs on the public releases repository, stable names and checksums, signing key custody, shared version numbering, the in-app update check, compatibility with third-party updaters, install guidance and independence from Google Play services.

## ADDED Requirements

### Requirement: Signed APK on the public releases repository
Each release SHALL attach signed release APKs of the open flavour to a GitHub Release in a separate public releases repository. The code repository stays private and SHALL NOT host any distributed binary, except the test builds that GitHub adds for a push to `main` (pre-releases tagged `test-<commit>`, bootstrap-foundation 7.32), which are not releases.

#### Scenario: Release appears publicly
- **WHEN** a release is published
- **THEN** its APK assets can be downloaded without signing in to GitHub

#### Scenario: No binaries in the code repository
- **WHEN** the release run completes
- **THEN** no APK is attached to any release of the private code repository

### Requirement: Universal and per-ABI APKs
Each release SHALL contain one universal APK and one APK each for `arm64-v8a`, `armeabi-v7a` and `x86_64`. All four SHALL share one application id, version name, version code and signing certificate.

#### Scenario: Four APKs per release
- **WHEN** the release assets are listed
- **THEN** exactly one universal and three per-ABI APKs are present

#### Scenario: Inconsistent package metadata
- **WHEN** the release check reads the APKs and one differs in version code
- **THEN** the release is not published

### Requirement: Stable versioned asset names and checksums
Assets SHALL be named `golpo-open-<version>-<abi>.apk` where `<abi>` is `universal`, `arm64-v8a`, `armeabi-v7a` or `x86_64`, and the release SHALL include `SHA256SUMS` listing every asset. Names SHALL never change between releases except for the version.

#### Scenario: Names follow the pattern
- **WHEN** version 1.4.0 is released
- **THEN** the universal APK is named `golpo-open-1.4.0-universal.apk`

#### Scenario: Checksum verifies
- **WHEN** a user runs a checksum check of the downloaded APK against `SHA256SUMS`
- **THEN** it matches

#### Scenario: Asset missing from the checksum file
- **WHEN** an asset is attached that `SHA256SUMS` does not list
- **THEN** the release check fails and nothing is published

### Requirement: Signing key custody
The release signing key SHALL be generated and held by the product owner. It MUST NOT be stored in the code repository, the releases repository, container images, a hosted CI service or release logs, and SHALL be available to the signing step only in the publish run the owner starts. A written backup procedure SHALL exist.

#### Scenario: Secret scan of repositories
- **WHEN** the secret scanner runs over both repositories
- **THEN** it finds no keystore or key password

#### Scenario: Log hygiene
- **WHEN** a signing run is inspected
- **THEN** the log shows no key material or password and shows only the certificate fingerprint

#### Scenario: Signing outside the publish run
- **WHEN** a command or job other than the publish run the owner starts executes
- **THEN** the signing step cannot read the key

### Requirement: Stable signing certificate
Every APK of every release SHALL be signed with the same certificate, whose SHA-256 fingerprint SHALL be published in the install guide and in each release's notes. The release check SHALL fail when an APK's certificate differs from the published fingerprint.

#### Scenario: Fingerprint matches
- **WHEN** the release check reads an APK's certificate
- **THEN** its fingerprint equals the published one

#### Scenario: Wrong key used
- **WHEN** an APK is signed with a different key
- **THEN** the release check fails and nothing is published

### Requirement: Version numbering shared with the store flavour
The version name SHALL come from the release tag (`v<major>.<minor>.<patch>`, optionally `-rc.<n>`) and the version code SHALL be computed from it by one deterministic rule used by both flavours. A tag that does not fit, or a version code not greater than the highest ever released, including withdrawn versions, SHALL fail the release. All APKs of a release share one version code.

#### Scenario: Same number in both flavours
- **WHEN** tag `v1.4.0` is released
- **THEN** the store and open Android builds have the same version name and version code

#### Scenario: Version code does not increase
- **WHEN** a tag would produce a version code not greater than the highest ever released, withdrawn versions included
- **THEN** the release fails before building

#### Scenario: Pre-release tag
- **WHEN** tag `v1.5.0-rc.1` is released
- **THEN** the GitHub Release is marked as a pre-release and the in-app update check ignores it

### Requirement: Release notes
Each release SHALL carry notes generated from the changelog, the certificate fingerprint, the checksum file name and a link to the install guide. Notes SHALL be written in plain language without commit hashes as the only content.

#### Scenario: Notes present
- **WHEN** a release is published
- **THEN** its notes list the user-visible changes since the previous release and the fingerprint

#### Scenario: No user-visible changes
- **WHEN** only chores changed since the previous release
- **THEN** the notes say "Maintenance release" and still list the fingerprint

### Requirement: In-app update check
The open Android flavour SHALL check the releases repository for a newer non-pre-release version at most once every 24 hours and when the user chooses "Check for updates". When one exists it SHALL tell the user the version and its notes and offer to open the download.

#### Scenario: New version exists
- **WHEN** the latest release is newer than the installed version
- **THEN** the app shows "Version 1.5.0 is available" with the notes and a Download button

#### Scenario: Already current
- **WHEN** the installed version equals the latest
- **THEN** the app shows "You have the latest version" after a manual check and nothing otherwise

#### Scenario: Rate limit or offline
- **WHEN** the lookup fails because the device is offline or the service limits requests
- **THEN** the app says the check could not be done right now and tries again no sooner than the next day unless the user retries

#### Scenario: No stable release yet
- **WHEN** the releases repository has no stable release
- **THEN** the app shows no banner and a manual check says "You have the latest version"

#### Scenario: Checks at most daily
- **WHEN** the app starts twice within 24 hours
- **THEN** only the first start makes a request

### Requirement: Updates are never silent and can be turned off
The app SHALL NOT download or install an update without the user tapping Download, and then SHALL hand the download to the system browser or installer so the platform shows its own install confirmation. The user SHALL be able to turn the automatic check off in Settings; when off, the app makes no request to the releases repository.

#### Scenario: Download is user-initiated
- **WHEN** a new version is announced
- **THEN** nothing is downloaded until the user taps Download

#### Scenario: Check turned off
- **WHEN** the user turns off "Check for updates"
- **THEN** no request is made to the releases repository, including on later launches

#### Scenario: Update control is accessible
- **WHEN** a screen reader focuses the update banner
- **THEN** it announces the version, the notes summary and the Download action, and the target is at least 44 pt

### Requirement: Compatible with third-party updaters
Release structure SHALL work with updaters that read GitHub Releases: one release per version tagged `v<version>`, APK assets with stable names, pre-releases flagged as such, and no release containing a mix of unrelated flavours. The install guide SHALL name the asset pattern to use.

#### Scenario: Updater selects the APK
- **WHEN** an updater filters assets by the pattern in the guide
- **THEN** it selects exactly one APK for a device ABI or the universal APK

#### Scenario: Latest is stable
- **WHEN** a pre-release exists newer than the last stable release
- **THEN** the repository's "latest release" still points to the stable release

### Requirement: Install instructions
The install guide SHALL explain how to download the APK, verify the checksum and certificate fingerprint, allow installs from the browser or file manager ("unknown sources"), install, and update, and how to run both flavours side by side.

#### Scenario: Guide covers unknown sources
- **WHEN** a reader follows the guide on a fresh device
- **THEN** the guide names the setting to allow installs from the chosen app and how to revoke it afterwards

#### Scenario: Guide commands run
- **WHEN** the documented checksum commands are run
- **THEN** they succeed for a published release

### Requirement: No Google Play services requirement
The open flavour SHALL install and run its core features (library, playback, downloads, plugins) on devices without Google Play services. Features that need them SHALL be hidden or explained, and Cast SHALL degrade gracefully.

#### Scenario: Device without Play services
- **WHEN** the open app starts on a device without Google Play services
- **THEN** it launches without errors and playback and downloads work

#### Scenario: Cast unavailable
- **WHEN** Cast cannot be initialised
- **THEN** the "Play on" picker lists the other outputs and shows no Cast entries or error dialog

#### Scenario: Declared dependencies
- **WHEN** the release check inspects the open APK's declared libraries
- **THEN** every Play services dependency is optional and listed with the feature that needs it

### Requirement: Minimum platform
The open APK SHALL support Android 8 (API 26) and later, the same as the store flavour.

#### Scenario: Minimum SDK check
- **WHEN** the release check reads the APK manifest
- **THEN** the minimum SDK is 26
