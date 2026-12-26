# Spec Delta

## Purpose

Defines how the open flavour reaches iOS users: an unsigned IPA and an AltStore source published from the public releases repository, the source's content, and the honest constraints of sideloading, including refresh, extensions, entitlements and background behaviour.

## ADDED Requirements

### Requirement: Unsigned IPA from the release run
The release run SHALL build the open flavour on a Mac as an unsigned IPA containing the app and its extensions, ready to be signed by the user's tool (AltStore). The IPA SHALL carry the open bundle id and the shared version number.

#### Scenario: IPA is produced
- **WHEN** the release run builds iOS
- **THEN** it produces `golpo-open-<version>.ipa` that contains no signing identity or provisioning profile

#### Scenario: Wrong bundle id
- **WHEN** the IPA's bundle id does not end in `.open`
- **THEN** the release check fails

### Requirement: AltStore source published from the releases repository
The releases repository SHALL publish `altstore/source.json`, an AltStore source that lists the open iOS app, at a stable public address. Users SHALL add that address in AltStore and receive updates there. The IPA SHALL be a release asset in the same repository.

#### Scenario: Source is reachable
- **WHEN** the source address is requested after a release
- **THEN** it returns valid JSON over HTTPS without authentication

#### Scenario: Release candidates are not listed
- **WHEN** a pre-release (`-rc.n`) is published
- **THEN** the source is unchanged and the IPA exists only as a GitHub release asset

#### Scenario: Update appears in AltStore
- **WHEN** a new stable release is published
- **THEN** the source lists the new version first with a download URL to its IPA

### Requirement: Source content
The source SHALL contain the app name, bundle id, developer name, description, icon, screenshots, tint colour, and for every version the version, build, date, size in bytes, download URL, minimum iOS version (16.1), release notes, and the description of the privacy permissions and entitlements the app uses.

#### Scenario: Version entry complete
- **WHEN** the source is read after release 1.4.0
- **THEN** its newest entry has version, date, size equal to the IPA size, a download URL, minimum iOS 16.1 and notes

#### Scenario: Permissions described
- **WHEN** the source's permission list is read
- **THEN** it names each privacy usage and entitlement the app declares, in plain language

#### Scenario: Required field missing
- **WHEN** a generated source lacks any required field
- **THEN** the release check fails and names the field

### Requirement: Source is validated against a pinned schema
The release run SHALL validate the generated source against a JSON schema of the AltStore source format kept in the repository at a pinned version. A source that does not validate SHALL NOT be published.

#### Scenario: Valid source
- **WHEN** the generated source is validated
- **THEN** validation passes

#### Scenario: Schema violation blocks release
- **WHEN** a field has the wrong type
- **THEN** validation fails and the release is not published

#### Scenario: Schema pin change
- **WHEN** the pinned schema file changes
- **THEN** the change is flagged for owner review

### Requirement: Source matches the published IPA
Before publishing, the publish run SHALL check that each version entry's size and download URL correspond to a real asset, and that the IPA checksum is listed in `SHA256SUMS`. Older entries SHALL be preserved unless a release is withdrawn.

#### Scenario: Size mismatch
- **WHEN** an entry's size differs from the asset size
- **THEN** the release check fails

#### Scenario: History kept
- **WHEN** release 1.5.0 is added
- **THEN** the entries for earlier non-withdrawn versions remain

### Requirement: Refresh constraint is stated and supported
Documentation and the open iOS app SHALL state that a sideloaded app signed with a personal Apple ID must be refreshed about every 7 days, that AltStore does this when its companion is reachable, and that free accounts limit how many apps and app ids can be active. The app SHALL work normally until the signature expires.

#### Scenario: Install guide explains refresh
- **WHEN** a reader follows the guide
- **THEN** it states the 7-day refresh, the active app limit and what happens when a refresh is missed

#### Scenario: About shows the note
- **WHEN** the user opens About in the open iOS app
- **THEN** it shows a short note that AltStore must refresh the app regularly

### Requirement: Live Activity extension may be removed
The app SHALL work when the signing tool removes the Live Activity widget extension to fit free-account limits. Without it the download progress surface on the lock screen and Dynamic Island SHALL be absent, and progress SHALL still show in the app and through the download finished and needs-attention notifications.

#### Scenario: Extension present
- **WHEN** the extension is installed
- **THEN** download progress appears as a Live Activity

#### Scenario: Extension removed
- **WHEN** the app runs without the extension
- **THEN** downloads start and finish normally and no error appears

#### Scenario: Build tested without extension
- **WHEN** the iOS build check builds a simulator app with the extension target removed
- **THEN** the app launches and the extension-absent journey passes

### Requirement: Entitlements that sideloading cannot grant degrade gracefully
The open iOS app SHALL NOT require any entitlement a personal-account signature cannot hold. Features depending on such entitlements SHALL be hidden or disabled with a plain explanation, and the documentation SHALL list the affected features and those that are not applicable (for example CarPlay).

#### Scenario: Feature list is published
- **WHEN** the install guide is read
- **THEN** it lists each feature unavailable or reduced when sideloaded and why

#### Scenario: Unavailable capability at run time
- **WHEN** the app detects that a capability is not granted
- **THEN** it disables the feature, explains why in plain language and does not crash

#### Scenario: No remote push dependency
- **WHEN** the open IPA's entitlements are inspected
- **THEN** none is required for core features and none depends on remote push

### Requirement: Background audio and downloads work when sideloaded
Playback in the background and on the lock screen, system media controls and background downloads SHALL work in the sideloaded open app, and resumed downloads SHALL continue after the app is relaunched.

#### Scenario: Background playback
- **WHEN** the app is sent to the background during playback
- **THEN** audio continues and lock-screen controls respond

#### Scenario: Background download
- **WHEN** a download is running and the app is backgrounded
- **THEN** it continues or resumes without losing progress

### Requirement: CarPlay is not part of the open iOS build
The open iOS build SHALL NOT claim CarPlay support and the source description SHALL NOT list it.

#### Scenario: No CarPlay entry
- **WHEN** the source description and the IPA entitlements are inspected
- **THEN** CarPlay does not appear

### Requirement: iOS install instructions
The install guide SHALL explain adding the source address in AltStore, installing, trusting, refreshing, updating and removing, with the constraints above, and SHALL state that SideStore is not tested but not blocked.

#### Scenario: Guide steps
- **WHEN** a reader follows the guide on a fresh device with AltStore
- **THEN** the steps lead to the app installed from the source

#### Scenario: SideStore note
- **WHEN** the guide is searched for SideStore
- **THEN** it says the same source may work but is not tested or supported

### Requirement: Source and IPA formats are not a store listing
The AltStore source SHALL describe only the open flavour and SHALL NOT reference the store flavour or any App Store listing.

#### Scenario: Source lists one app
- **WHEN** the source is parsed
- **THEN** it lists exactly one app with the open bundle id
