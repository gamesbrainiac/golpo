# Spec Delta

## MODIFIED Requirements

### Requirement: Bundled first-party plugins
The app SHALL ship with the first-party plugins packaged in the app binary, signed by the Golpo first-party key and verified like any other plugin on every load. The open edition SHALL install and enable them on first launch and SHALL restore removed ones through "Restore built-in plugins". The store edition SHALL start with no plugin installed and SHALL only offer them (see "Plugins offered in Settings"). In both editions a newer bundled version shipped in an app update SHALL be applied under the update rules, to an installed plugin only.

#### Scenario: First launch has first-party plugins
- **WHEN** the open edition launches for the first time, offline
- **THEN** the plugin list shows the bundled first-party plugins as installed, enabled and labelled "Golpo"

#### Scenario: First launch of the store edition installs no plugin
- **WHEN** the store edition launches for the first time
- **THEN** no plugin is installed, no plugin code runs and no request is made for a plugin

#### Scenario: Removed bundled plugin can be restored
- **WHEN** the user of the open edition removes a bundled plugin and later taps "Restore built-in plugins"
- **THEN** the bundled version is reinstalled with fresh, empty data

#### Scenario: Newer bundled version after an app update
- **WHEN** an app update ships a newer, first-party-signed version of an installed bundled plugin with the same permissions
- **THEN** the newer version replaces the installed one on next launch and the plugin's data and sign-in are kept

### Requirement: Install from URL, QR code or file
In both editions the user SHALL be able to install a plugin by entering an HTTPS URL, scanning a QR code containing such a URL, or opening a package file shared to the app. The package SHALL pass all package validation before any consent screen is shown.

#### Scenario: Install from scanned QR code
- **WHEN** the user scans a QR code with an HTTPS package URL
- **THEN** the host downloads and validates the package and shows the install consent screen

#### Scenario: Non-HTTPS URL refused
- **WHEN** the user enters an `http://` package URL
- **THEN** the host refuses with "Plugins can only be downloaded over a secure connection"

#### Scenario: Invalid package file
- **WHEN** the user opens a package file that fails validation with `package.hash-mismatch`
- **THEN** the host shows "This plugin is damaged or has been tampered with" and offers no way to install it

### Requirement: Install from a repository address
In both editions the user SHALL be able to enter a GitHub repository address (`https://github.com/<owner>/<repo>`). The host SHALL find the latest published release that is not a pre-release, select its `.golpo` asset, and continue as for a package URL. The repository address SHALL be remembered as the plugin's source.

#### Scenario: Repository with one package
- **WHEN** the user enters a repository address whose latest release has one `.golpo` asset
- **THEN** the host downloads and validates that asset and shows the consent screen naming the repository and release version

#### Scenario: Several packages in the release
- **WHEN** the latest release has more than one `.golpo` asset
- **THEN** the host lists them by file name and the user chooses one

#### Scenario: No package found
- **WHEN** the repository has no release, or its latest release has no `.golpo` asset
- **THEN** the host shows "No Golpo plugin was found in this repository's latest release" and installs nothing

#### Scenario: Repository lookup unavailable
- **WHEN** the lookup fails because the device is offline or the service limits requests
- **THEN** the host says the repository could not be checked right now and offers Retry

#### Scenario: Address that is not a repository
- **WHEN** the user enters an HTTPS address that is neither a repository address nor a package
- **THEN** the host explains what kinds of link it accepts

### Requirement: Install from a manifest link or manifest file
In both editions the user SHALL be able to paste an HTTPS link to a `manifest.json`, or open a `manifest.json` file shared to the app and then pick its bundle file. The host SHALL fetch the bundle from beside a linked manifest, validate the unpacked package as for an archive, and then show the normal consent screen. Downloads SHALL follow the secure-redirect rules.

#### Scenario: Install from a manifest link
- **WHEN** the user pastes an HTTPS link to a `manifest.json` and the bundle beside it matches its hash
- **THEN** the host validates the package and shows the install consent screen

#### Scenario: Manifest file with a picked bundle
- **WHEN** the user opens a `manifest.json` shared to the app and picks the bundle file it names
- **THEN** the host validates the pair and shows the install consent screen

#### Scenario: Wrong bundle picked
- **WHEN** the picked file does not match the manifest's hash
- **THEN** the host shows "This plugin is damaged or has been tampered with" and offers no way to install it

#### Scenario: Bundle missing
- **WHEN** the bundle named by the manifest is not found beside it
- **THEN** the host shows "The plugin file named in this manifest was not found next to it" and installs nothing

#### Scenario: Bundle on another host
- **WHEN** the manifest names a bundle on a different host
- **THEN** the host shows "The plugin file must be hosted next to its manifest" and fetches nothing from that host

### Requirement: Manifest-link installs keep trust, consent and updates unchanged
A plugin installed from the unpacked form SHALL have the same trust levels, consent screen, update source and update rules as one installed from a package. An unsigned unpacked plugin SHALL be unverified, with the mandatory unverified warning and risk tick, which cannot be switched off in any build flavour.

#### Scenario: Unsigned manifest link shows the warning
- **WHEN** the user installs from a manifest link with no signature
- **THEN** the consent screen shows "Unverified plugin — Golpo cannot confirm who made this" and requires the risk tick

#### Scenario: Update source is the manifest link
- **WHEN** the consent screen is shown for a manifest link
- **THEN** it states that Golpo will contact that address to look for updates, and later checks compare the manifest's version and apply the link update rules

#### Scenario: Manifest link entry is accessible
- **WHEN** a screen reader focuses the manifest error message after a failed install
- **THEN** it announces the message text and the Retry action

### Requirement: Plugin list screen
Settings SHALL include a Plugins screen listing each installed plugin with icon, name, publisher, trust badge, capability chips, status (enabled, disabled, needs update, paused, revoked, damaged) and an enable toggle, plus an "Add plugin" action, matching the mockups.

#### Scenario: List shows status
- **WHEN** one plugin is enabled and one is paused after repeated errors
- **THEN** the list shows the first with its toggle on and the second with "Paused after repeated errors"

#### Scenario: Texts capability chip
- **WHEN** the list shows a plugin that declares `texts`
- **THEN** its capability chips include "Texts" and a screen reader reads the chip as "Texts capability"

#### Scenario: Empty list
- **WHEN** the user of the open edition has removed every plugin
- **THEN** the screen shows an empty state with "Add plugin" and "Restore built-in plugins" actions

#### Scenario: Empty list in the store edition
- **WHEN** the user of the store edition opens the Plugins screen with no plugin installed
- **THEN** the screen lists the offered plugins, each with an Install button, and an "Add plugin" action

### Requirement: Plugin host in the app
The app SHALL start the plugin host only after its first frame and after the library is open, apply the revocation list before any plugin runs, install the bundled plugins on first launch in the open edition only, keep a bundled plugin the user removed removed across restarts until the user restores or installs it, and keep a credit suspension across restarts until the user re-enables the plugin. A release build SHALL never install or load a plugin signed with the development key. When the plugin host cannot start, the library and the player SHALL keep working and the Plugins screens SHALL say that plugins could not start and why.

#### Scenario: Removed built-in plugin stays removed after a restart
- **WHEN** the user of the open edition removes a bundled plugin and the app restarts
- **THEN** the plugin is not installed again and "Restore built-in plugins" offers it

#### Scenario: Development-signed plugins are not loaded in release builds
- **WHEN** a release build whose bundled plugins are signed with the development key launches
- **THEN** no plugin is installed or loaded and the plugin host reports "Built-in plugins are not signed for release"

#### Scenario: Credit suspension survives a restart
- **WHEN** a plugin was suspended after an unexplained credit drop and the app restarts
- **THEN** the plugin is still suspended with the same reason until the user re-enables it

#### Scenario: Plugin host failure leaves the library usable
- **WHEN** the plugin host cannot start and the user opens the Plugins screen
- **THEN** the screen shows "Plugins could not start" with the reason, and the Library tab still lists the books

## REMOVED Requirements

### Requirement: App Store-safe mode
**Reason**: owner decision of 2026-12-26 (late evening): the store edition installs any plugin, as the open edition does.
**Migration**: the install requirements above apply to both editions; what still differs between the editions is in the `build-flavours` capability.

## ADDED Requirements

### Requirement: Plugins offered in Settings
The store edition SHALL offer the first-party plugins that this build ships (LibriVox and Open Library; a development build also ships Project Gutenberg) under Settings, Plugins, in the heading "Plugins from Golpo". Each entry SHALL show the plugin's name, one sentence saying what it does, and either "Installed" or an Install button.

#### Scenario: Offered plugins are listed with what they do
- **WHEN** the user of the store edition opens Settings, Plugins, Add plugin with nothing installed
- **THEN** each offered plugin shows its name, one sentence about it and an Install button

#### Scenario: Offered plugin is accessible
- **WHEN** a screen reader traverses an offered entry at 200% text size
- **THEN** it reads the name, the sentence and the state, announces "Install LibriVox" as a button with a 44 pt target, and no text is cut off

### Requirement: Installing an offered plugin
Installing an offered plugin SHALL read the package from the app itself, without network access, and SHALL show the normal install consent screen before anything is stored. A package that is not first-party signed, or whose id or version differs from its entry, SHALL be refused before that screen.

#### Scenario: Installing an offered plugin asks first
- **WHEN** the user taps Install on LibriVox
- **THEN** the consent screen shows the "Golpo" badge and what LibriVox can access, without the unverified warning, and nothing is installed yet

#### Scenario: Offered plugin installs offline
- **WHEN** the user accepts the consent screen of an offered plugin while the device is offline
- **THEN** the plugin is installed and enabled and its entry shows "Installed"

#### Scenario: Declining an offered plugin
- **WHEN** the user taps Cancel on the consent screen of an offered plugin
- **THEN** nothing is installed and its entry still shows the Install button

#### Scenario: Offered package that is not from Golpo
- **WHEN** the package of an offered entry is not signed by the first-party key
- **THEN** the install is refused before the consent screen and nothing is stored

#### Scenario: Offered plugin is damaged
- **WHEN** the package of an offered entry cannot be read
- **THEN** the screen says that this plugin could not be installed and the other offered plugins can still be installed

### Requirement: Removing and reinstalling an offered plugin
In the store edition a removed first-party plugin SHALL stay removed across restarts and app updates and SHALL be offered again. Installing it again SHALL show the consent screen and SHALL start with fresh, empty data.

#### Scenario: Removed offered plugin is offered again
- **WHEN** the user of the store edition removes LibriVox and restarts the app
- **THEN** LibriVox is not installed and its entry shows the Install button

#### Scenario: Offered plugin installed again
- **WHEN** the user installs LibriVox again after removing it
- **THEN** the consent screen is shown and LibriVox starts with its default settings and no stored key

### Requirement: Updating an existing store installation
An app update to the store edition that installs any plugin SHALL keep every installed plugin, its enabled state, settings, sign-in and stored keys, without asking for consent again unless its permissions change. It SHALL NOT install a plugin that was not installed before the update.

#### Scenario: Installed plugins survive the store update
- **GIVEN** a store installation with LibriVox installed and "Download from" set to TorBox
- **WHEN** the app is updated and launched
- **THEN** LibriVox is still installed and enabled with the same settings and stored key

#### Scenario: Store update installs nothing new
- **GIVEN** a store installation from which the user removed Open Library
- **WHEN** the app is updated and launched
- **THEN** Open Library is still not installed and is offered in Settings

### Requirement: Restoring a backup does not install plugins
Importing a library backup SHALL NOT install, enable or remove a plugin in either edition. Restored books SHALL be playable without the plugin that once found them.

#### Scenario: Restore into a store edition without plugins
- **WHEN** a backup made in an installation with plugins is imported into a store edition with none
- **THEN** the library, progress and bookmarks appear and no plugin is installed

### Requirement: Reporting a problem with a plugin
In both editions the plugin detail screen SHALL offer "Report a problem with this plugin" for every installed plugin. It SHALL show the address it is about to open and, after the user agrees, open Golpo's public GitHub issues page in the system browser with a title and text that hold only the plugin's name and version. The app SHALL send nothing itself. The prefilled text SHALL hold no setting, key, account, library, device or edition detail.

#### Scenario: Report opens the issues page
- **WHEN** the user taps "Report a problem with this plugin" for "Example Books" 1.2.0 and then Open
- **THEN** the system browser opens a new issue at `https://github.com/gamesbrainiac/golpo/issues/new` that names "Example Books" and 1.2.0

#### Scenario: Report holds nothing about the person
- **GIVEN** a signed-in plugin with a stored key and changed settings
- **WHEN** the report address is made
- **THEN** it holds the plugin's name and version and fixed text, and nothing else

#### Scenario: Cancelling a report
- **WHEN** the user taps Cancel where the address is shown
- **THEN** no browser is opened and nothing is requested

#### Scenario: Hostile plugin name in a report
- **WHEN** the plugin's name holds `&body=`, a line break, a backtick, `@someone` and a direction-changing character
- **THEN** the address has only the parameters title and body, and the name appears shortened to its limit as plain text that mentions nobody

#### Scenario: No browser for a report
- **WHEN** the address cannot be opened
- **THEN** the screen says "GitHub could not be opened" and shows the address of the issues page as text that can be copied

#### Scenario: Report button is accessible
- **WHEN** a screen reader traverses the detail screen at 200% text size
- **THEN** it announces "Report a problem with this plugin, opens GitHub in your browser" as a button with a 44 pt target

### Requirement: Ids of the first-party plugins are reserved
In both editions the host SHALL refuse a package from any source whose id is the id of a plugin in the app's bundled index, placeholder entries included, unless the package is signed by the first-party key. The refusal SHALL come before the consent screen.

#### Scenario: Stranger's package with a Golpo plugin id
- **GIVEN** LibriVox is not installed
- **WHEN** the user opens an unsigned package whose id is `org.golpo.librivox`
- **THEN** the install is refused with "This plugin uses the id of a Golpo plugin, but it was not made by Golpo" and nothing is stored

#### Scenario: Golpo's own package from a link
- **WHEN** the user installs a first-party-signed package with the id `org.golpo.librivox` from a link
- **THEN** the consent screen shows the "Golpo" badge

### Requirement: A fresh install inherits no stored secrets
Before a plugin id that is not installed is installed, the host SHALL delete every secure-storage entry left under that id, for example by an earlier installation of the app on iOS. If they cannot be deleted, the install SHALL fail and store nothing.

#### Scenario: Leftover key from an earlier installation
- **GIVEN** the platform keychain still holds a key of `org.example.store` from a deleted installation of the app
- **WHEN** the user installs a plugin with the id `org.example.store`
- **THEN** the plugin finds no stored key
