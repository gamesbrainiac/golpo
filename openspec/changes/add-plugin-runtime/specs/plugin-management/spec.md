# Spec Delta

## Purpose

Lets users discover, verify, install, configure, update, pause and remove plugins with informed consent about what each plugin can access, applies publisher trust and store-policy restrictions, and gives each plugin a settings and account screen.

## ADDED Requirements

### Requirement: Bundled first-party plugins
The app SHALL ship with the first-party plugins packaged in the app binary, signed by the Golpo first-party key, installed and enabled on first launch, and verified like any other plugin on every load. A newer bundled version shipped in an app update SHALL be applied under the update rules, and bundled plugins SHALL be restorable to the bundled version after removal.

#### Scenario: First launch has first-party plugins
- **WHEN** the app launches for the first time, offline
- **THEN** the plugin list shows the bundled first-party plugins as installed, enabled and labelled "Golpo"

#### Scenario: Removed bundled plugin can be restored
- **WHEN** the user removes a bundled plugin and later taps "Restore built-in plugins"
- **THEN** the bundled version is reinstalled with fresh, empty data

#### Scenario: Newer bundled version after an app update
- **WHEN** an app update ships a newer, first-party-signed version of a bundled plugin with the same permissions
- **THEN** the newer version replaces the installed one on next launch and the plugin's data and sign-in are kept

### Requirement: Installing a plugin id that is already installed
Installing a package whose `id` matches an installed plugin, from any source, SHALL be handled as an update of that plugin: the publisher key must match the pinned key or a valid rotation, an unsigned package SHALL never replace a signed plugin, downgrades are refused, and permission changes need re-consent. It SHALL never be treated as a fresh install that inherits the installed plugin's data.

#### Scenario: Unsigned package with the id of a signed plugin
- **WHEN** the user opens an unsigned package whose id equals an installed signed plugin
- **THEN** the install is refused with "This plugin is already installed from a different publisher" and the installed plugin and its data are unchanged

#### Scenario: Different key for an installed id
- **WHEN** a link install delivers a package signed by a different key for an installed id
- **THEN** the install is refused with "This update is from a different publisher"

#### Scenario: Same key for an installed id
- **WHEN** a file install delivers a newer version signed by the pinned key
- **THEN** the host shows it as an update of the installed plugin, with the permission changes if any

### Requirement: Install from URL, QR code or file
Outside App Store-safe mode, the user SHALL be able to install a plugin by entering an HTTPS URL, scanning a QR code containing such a URL, or opening a package file shared to the app. The package SHALL pass all package validation before any consent screen is shown.

#### Scenario: Install from scanned QR code
- **WHEN** the user scans a QR code with an HTTPS package URL
- **THEN** the host downloads and validates the package and shows the install consent screen

#### Scenario: Non-HTTPS URL refused
- **WHEN** the user enters an `http://` package URL
- **THEN** the host refuses with "Plugins can only be downloaded over a secure connection"

#### Scenario: Invalid package file
- **WHEN** the user opens a package file that fails validation with `package.hash-mismatch`
- **THEN** the host shows "This plugin is damaged or has been tampered with" and offers no way to install it

### Requirement: Package downloads follow secure redirects
When downloading a package from a URL the host SHALL follow up to 5 redirects, SHALL require HTTPS at every hop, SHALL refuse private and loopback addresses, and SHALL stop when the response exceeds the package size limit. The package SHALL be validated only after the final response is fully downloaded.

#### Scenario: Release asset redirect
- **WHEN** the user enters a package URL that redirects twice over HTTPS to a file host
- **THEN** the host follows the redirects, downloads the package, validates it and shows the consent screen

#### Scenario: Redirect to an insecure address
- **WHEN** a package URL redirects to an `http://` address
- **THEN** the download is refused with "Plugins can only be downloaded over a secure connection"

#### Scenario: Too many redirects
- **WHEN** a package URL redirects more than 5 times
- **THEN** the download is refused with a message that the link could not be followed

#### Scenario: Oversized download
- **WHEN** the response grows beyond the package size limit
- **THEN** the download is aborted and nothing is staged

### Requirement: Install from a repository address
Outside App Store-safe mode, the user SHALL be able to enter a GitHub repository address (`https://github.com/<owner>/<repo>`). The host SHALL find the latest published release that is not a pre-release, select its `.golpo` asset, and continue as for a package URL. The repository address SHALL be remembered as the plugin's source.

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

### Requirement: Updates for plugins installed from a link
The host SHALL remember the repository address or package URL a plugin was installed from and SHALL check it for a newer version at most once a day and when the user chooses "Check for updates". An update SHALL never install without the user tapping Update, and SHALL obey the same publisher-key, downgrade and permission re-consent rules as every other update; a signed plugin never accepts an unsigned release. Plugins installed from a file have no update source.

#### Scenario: New release in the repository
- **GIVEN** a plugin installed from a repository address at version 1.2.0
- **WHEN** the repository's latest release contains version 1.3.0
- **THEN** the plugin detail screen and the plugin list show "Update available" and nothing is installed yet

#### Scenario: Update from a link applies re-consent
- **WHEN** the user taps Update and the new version adds a network domain
- **THEN** the permission change screen is shown and the old version keeps running until the user approves

#### Scenario: Unsigned plugin update
- **GIVEN** an unsigned plugin installed from a repository
- **WHEN** the user taps Update
- **THEN** the full consent screen is shown again with "Golpo cannot confirm this update is from the same author" and the risk tick is required

#### Scenario: Unsigned release of a signed plugin
- **GIVEN** a signed plugin installed from a repository
- **WHEN** the repository's latest release is unsigned
- **THEN** the update is refused with "This update is not signed by the plugin's publisher" and the installed version keeps running

#### Scenario: Signed plugin update with a different key
- **WHEN** the newer package is signed by a different publisher key without a valid rotation statement
- **THEN** the update is refused with "This update is from a different publisher"

#### Scenario: Update checks can be turned off
- **WHEN** the user turns off "Check for updates" for a plugin
- **THEN** the host makes no further requests to that plugin's source

#### Scenario: Installed from a file
- **WHEN** the user opens the detail screen of a plugin installed from a file
- **THEN** it states that updates must be installed by hand and offers no update check

#### Scenario: Update source disclosed
- **WHEN** the consent screen is shown for an install from a link
- **THEN** it states that Golpo will contact that address to look for updates

### Requirement: Trust levels
Each installed plugin SHALL have exactly one trust level: `first-party` (signed by the Golpo first-party key) or `unverified` (unsigned, or signed by any other key). A publisher key of an unverified plugin is still pinned for updates. Verified publishers are deferred to a later change. The trust level SHALL be shown wherever the plugin is named in management screens.

#### Scenario: First-party badge
- **WHEN** a package is signed by the Golpo first-party key
- **THEN** the consent screen and plugin detail show the "Golpo" badge

#### Scenario: Signed by an unknown key
- **WHEN** a package is signed by a publisher key that is not the first-party key
- **THEN** it is unverified with the warning, and its key is pinned for later updates

#### Scenario: Unverified warning
- **WHEN** a package is unsigned or signed by an unknown key
- **THEN** the consent screen shows a danger-coloured warning "Unverified plugin — Golpo cannot confirm who made this" and requires the user to tick "I understand the risk" before Install is enabled

#### Scenario: Trust badge is accessible
- **WHEN** a screen reader focuses a plugin row
- **THEN** it announces the plugin name, trust level and enabled state together

### Requirement: Pre-install consent summary
Before installing, the host SHALL show a consent screen listing the plugin name, version, publisher, trust level, each declared capability in plain language, each network domain, each sign-in domain, whether it uses secure storage, and its settings count. Nothing SHALL be stored or executed until the user taps Install.

#### Scenario: Consent lists what the plugin can access
- **WHEN** the consent screen opens for a plugin with `search`, `account`, domains `api.mockstore.test`, `cdn.mockstore.test` and sign-in domain `login.mockstore.test`
- **THEN** it lists "Search its catalogue", "Sign in to your account and use credits with your confirmation", both domains, "Signs in at login.mockstore.test" and "Stores sign-in tokens securely on this device"

#### Scenario: Unverified account plugin gets a strong warning
- **WHEN** the consent screen opens for an unverified plugin declaring `account`
- **THEN** it shows, in addition to the unverified warning, "This plugin will ask for your store password and can use your credits. Only install it if you trust its author." and Install stays disabled until the risk tick is set

#### Scenario: Consent lists the texts capability
- **WHEN** the consent screen opens for a plugin with `texts` and domain `www.gutenberg.org`
- **THEN** it lists "Texts: find and download ebooks to read alongside audiobooks", the domain, and no secure-storage line when the plugin does not use it

#### Scenario: Cancel leaves no trace
- **WHEN** the user taps Cancel on the consent screen
- **THEN** no plugin files, storage or settings remain on the device

#### Scenario: Consent screen supports large text
- **WHEN** the system text size is set to 200%
- **THEN** the consent screen reflows without truncating domains or capability lines and the Install and Cancel buttons remain reachable at 44 pt or larger

### Requirement: Unsupported API version handling
The host SHALL refuse to install a plugin whose API version is incompatible. An installed plugin that becomes incompatible after an app update SHALL be kept installed, disabled with status "Needs update", and its data retained until the user updates or removes it.

#### Scenario: Plugin needs newer app
- **WHEN** the user tries to install a plugin with `apiVersion` newer than the host supports
- **THEN** install is refused with "This plugin needs a newer version of Golpo. Update the app to use it."

#### Scenario: Installed plugin becomes incompatible
- **WHEN** an app update drops support for an installed plugin's API major
- **THEN** the plugin shows "Needs update", is not called, and its account data is retained

### Requirement: Enable and disable
The user SHALL be able to enable or disable each plugin from the plugin list toggle. A disabled plugin SHALL not be loaded, called, or contacted for sync, and its in-flight calls SHALL be cancelled; its data and account state SHALL be kept.

#### Scenario: Disable stops calls immediately
- **WHEN** the user switches a plugin's toggle off while a search is in flight
- **THEN** the in-flight call is cancelled and the plugin receives no further calls

#### Scenario: Re-enable keeps sign-in
- **WHEN** the user switches the plugin back on
- **THEN** the plugin's account status is unchanged and no new sign-in is required

#### Scenario: Toggle is accessible
- **WHEN** a screen reader focuses a plugin's toggle
- **THEN** it announces "<plugin name>, on" or "off" as a switch with a 44 pt target

### Requirement: Updates with permission re-consent
The host SHALL apply updates (bundled versions from app updates, link-installed plugins, see "Updates for plugins installed from a link", and same-id installs) only if the package has the same id and a publisher key that matches the pinned one (or is a valid rotation). If the update adds capabilities, domains, sign-in domains or secure storage, the user MUST approve a screen showing only the added and removed permissions first.

#### Scenario: Update with no permission change
- **WHEN** a signed plugin's update keeps the same capabilities and domains
- **THEN** the host may install it after verification with a single "Update" tap, without a permission screen

#### Scenario: Update adds a domain
- **WHEN** an update adds network domain `analytics.example.com`
- **THEN** the host shows "New: can contact analytics.example.com" and keeps the old version running until the user approves

#### Scenario: Update signed by a different key
- **WHEN** an update with the same id is signed by a different publisher key without a valid rotation statement
- **THEN** the host refuses the update and shows "This update is from a different publisher"

#### Scenario: Version downgrade refused
- **WHEN** an update package's version is lower than the installed version
- **THEN** the host refuses it as a downgrade

### Requirement: Revocation
The app SHALL ship a revocation list signed by the first-party key, listing package hashes and publisher key ids with a reason, and updated with each app release. The host SHALL disable any installed plugin whose package hash or publisher key is on the list, tell the user why, and keep it disabled until it is updated to a non-revoked version or removed.

#### Scenario: Revoked plugin disabled
- **WHEN** an app update ships a revocation list marking an installed plugin version as revoked for "malicious behaviour"
- **THEN** the plugin is disabled, its toggle is locked, and the detail screen shows "Disabled by Golpo: malicious behaviour"

#### Scenario: Revocation status survives offline
- **WHEN** the app restarts offline after a revocation was applied
- **THEN** the plugin remains disabled

#### Scenario: Tampered revocation list
- **WHEN** the shipped revocation list fails verification against the first-party key
- **THEN** the host keeps the last verified list, reports the failure in the app log, and loads no plugin that the last verified list revokes

### Requirement: Removal with data wipe
Removing a plugin SHALL first call `signOut` when signed in (bounded by its time limit), then delete its bundle, key-value storage, secure storage, cookie jar, settings and logs. Books already downloaded through the plugin SHALL remain in the library.

#### Scenario: Remove wipes plugin data
- **WHEN** the user confirms "Remove plugin" for a signed-in account plugin
- **THEN** after removal no keychain entry, storage entry, cookie or log for that plugin id remains

#### Scenario: Remove keeps downloaded books
- **WHEN** a plugin with two downloaded books is removed
- **THEN** both books remain playable in the library

#### Scenario: Remove while offline
- **WHEN** the user removes a signed-in plugin while offline
- **THEN** the local data is still wiped and the user is told the store session could not be signed out remotely

### Requirement: Removing a plugin cancels its in-progress downloads
Removing a plugin SHALL cancel that plugin's in-progress downloads, audiobooks and companion texts alike (queued, waiting, transferring, paused, being checked, and those needing attention), before the plugin is removed, so that no download calls a plugin that is already gone. The remove confirmation SHALL state, only when at least one download is in progress, how many are in progress and that they will be cancelled ("2 downloads from this plugin are in progress and will be cancelled."; "1 download from this plugin is in progress and will be cancelled."); with none in progress its wording SHALL be unchanged. The count SHALL be read when the confirmation opens and the cancellation SHALL cover whatever is in progress when the user confirms. Cancelling goes through the download manager's normal cancel (partial files removed, no failure notice, no retry prompt, companion text cards back to their state before the download). Finished books and linked texts SHALL stay and remain playable and readable, and a book that is already being added to the library when the removal starts SHALL stay and is not counted. Downloads of other plugins SHALL be untouched. The result SHALL be announced once, with the number cancelled ("Removed Mock Store. 2 downloads cancelled."), and a removal that fails after cancelling SHALL say that the plugin is still installed and how many downloads were cancelled.

#### Scenario: Removal with no downloads in progress keeps its wording
- **WHEN** the user opens the remove confirmation of a plugin with no download in progress
- **THEN** the confirmation has no sentence about downloads

#### Scenario: Removal states how many downloads will be cancelled
- **WHEN** the user opens the remove confirmation of a plugin with 3 downloads in progress
- **THEN** the confirmation says "3 downloads from this plugin are in progress and will be cancelled."

#### Scenario: Confirming removal cancels the in-progress downloads
- **WHEN** the user confirms the removal of a plugin with 2 downloads in progress
- **THEN** the 2 downloads are cancelled before the plugin is removed and the result says "Removed Mock Store. 2 downloads cancelled."

#### Scenario: Cancelling the remove dialog cancels nothing
- **WHEN** the user opens the remove confirmation of a plugin with 2 downloads in progress and cancels the dialog
- **THEN** no download is cancelled and the plugin stays installed

### Requirement: Plugin list screen
Settings SHALL include a Plugins screen listing each installed plugin with icon, name, publisher, trust badge, capability chips, status (enabled, disabled, needs update, paused, revoked, damaged) and an enable toggle, plus an "Add plugin" action, matching the mockups.

#### Scenario: List shows status
- **WHEN** one plugin is enabled and one is paused after repeated errors
- **THEN** the list shows the first with its toggle on and the second with "Paused after repeated errors"

#### Scenario: Texts capability chip
- **WHEN** the list shows a plugin that declares `texts`
- **THEN** its capability chips include "Texts" and a screen reader reads the chip as "Texts capability"

#### Scenario: Empty list
- **WHEN** the user has removed every plugin
- **THEN** the screen shows an empty state with "Add plugin" and "Restore built-in plugins" actions

### Requirement: Plugin detail screen
Tapping a plugin SHALL open a detail screen with an account card (when the plugin has `account`: sign-in state, display name, credit balance, owned count, Sign in / Sign out), settings rows generated from its settings schema, a "What this plugin can access" section, version and publisher, a link to its log, and a Remove action, matching the mockups.

#### Scenario: Signed-in account card
- **WHEN** the detail screen opens for a signed-in account plugin
- **THEN** the account card shows the display name, credit balance and owned count from `getAccount`

#### Scenario: Account card offline
- **WHEN** the detail screen opens while offline
- **THEN** the account card shows the last known values labelled with when they were updated

#### Scenario: Settings rows edit values
- **WHEN** the user changes the `region` enum setting to `uk`
- **THEN** the value is saved and the next plugin call reads `uk` from `host.settings.get('region')`

#### Scenario: Detail screen is accessible
- **WHEN** a screen reader traverses the detail screen
- **THEN** each section has a heading, each settings row announces its label and value, and Remove announces "Remove <plugin name>" as a button with a 44 pt target

### Requirement: App Store-safe mode
The app SHALL have a build-time and remotely-unchangeable App Store-safe mode flag (on in the store flavour). When on, only the bundled plugins can be installed or restored; URL, repository, manifest, QR and file installs and unverified plugins SHALL be unavailable and not shown.

#### Scenario: Sideload entry points hidden
- **WHEN** App Store-safe mode is on and the user opens "Add plugin"
- **THEN** only the plugins from Golpo are offered, without "Restore built-in plugins" and with no link, QR or file option

#### Scenario: Opening a package file in safe mode
- **WHEN** App Store-safe mode is on and a plugin package file is shared to the app
- **THEN** the host declines with "Installing plugins from files isn't available in this version" and installs nothing

#### Scenario: No remote catalogue in safe mode
- **WHEN** App Store-safe mode is on and the user opens "Add plugin" while online
- **THEN** no request is made to any plugin directory or package host

### Requirement: Install from a manifest link or manifest file
Outside App Store-safe mode, the user SHALL be able to paste an HTTPS link to a `manifest.json`, or open a `manifest.json` file shared to the app and then pick its bundle file. The host SHALL fetch the bundle from beside a linked manifest, validate the unpacked package as for an archive, and then show the normal consent screen. Downloads SHALL follow the secure-redirect rules.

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

### Requirement: Repository releases with manifest and bundle assets
When a GitHub repository's latest release has no `.golpo` asset but has a `manifest.json` asset and the bundle it names, the host SHALL install from those assets. The order of precedence SHALL be: a `.golpo` asset first, then the manifest and bundle assets. The repository address SHALL be remembered as the plugin's source.

#### Scenario: Release with manifest and bundle only
- **WHEN** the latest release has `manifest.json` and `plugin.js` but no `.golpo` asset
- **THEN** the host validates them as an unpacked package and shows the consent screen naming the repository and release version

#### Scenario: Both forms present
- **WHEN** the latest release has a `.golpo` asset and also `manifest.json` and a bundle
- **THEN** the host uses the `.golpo` asset

#### Scenario: Manifest asset without its bundle
- **WHEN** the latest release has `manifest.json` but not the bundle it names
- **THEN** the host shows the "plugin file not found" message and installs nothing

### Requirement: Manifest-link installs keep trust, consent and updates unchanged
A plugin installed from the unpacked form SHALL have the same trust levels, consent screen, update source and update rules as one installed from a package. An unsigned unpacked plugin SHALL be unverified, with the mandatory unverified warning and risk tick, which cannot be switched off in any build flavour. The unpacked form SHALL NOT be available in App Store-safe mode.

#### Scenario: Unsigned manifest link shows the warning
- **WHEN** the user installs from a manifest link with no signature
- **THEN** the consent screen shows "Unverified plugin — Golpo cannot confirm who made this" and requires the risk tick

#### Scenario: Update source is the manifest link
- **WHEN** the consent screen is shown for a manifest link
- **THEN** it states that Golpo will contact that address to look for updates, and later checks compare the manifest's version and apply the link update rules

#### Scenario: Manifest link hidden in safe mode
- **WHEN** App Store-safe mode is on
- **THEN** no manifest link, manifest file or manifest-release entry point is shown and no request is made for one

#### Scenario: Manifest link entry is accessible
- **WHEN** a screen reader focuses the manifest error message after a failed install
- **THEN** it announces the message text and the Retry action

### Requirement: Plugin host in the app
The app SHALL start the plugin host only after its first frame and after the library is open, apply the revocation list before any plugin runs, install the bundled plugins on first launch, keep a bundled plugin the user removed removed across restarts until "Restore built-in plugins", and keep a credit suspension across restarts until the user re-enables the plugin. A release build SHALL never install or load a plugin signed with the development key. When the plugin host cannot start, the library and the player SHALL keep working and the Plugins screens SHALL say that plugins could not start and why.

#### Scenario: Removed built-in plugin stays removed after a restart
- **WHEN** the user removes a bundled plugin and the app restarts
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

### Requirement: Choosing book details from metadata plugins
A book whose lookup kept candidates SHALL offer "Review details" in its actions, and any book SHALL offer "Find details online" while an enabled plugin declares `metadata`. Both open a sheet listing up to 10 candidates best first, each with title, authors, year, a cover thumbnail and the name of the plugin that found it, as plain text. Nothing about the book SHALL change until the user chooses a candidate; choosing one SHALL apply its title, author and cover. The sheet SHALL give each candidate one screen reader label and a 44 pt target and work at 200% text size and in landscape.

#### Scenario: Review kept candidates
- **WHEN** the user opens "Review details" for a book whose lookup kept three low-confidence candidates
- **THEN** the sheet lists the three candidates best first, each naming the plugin that found it

#### Scenario: Choose a candidate
- **WHEN** the user chooses the candidate "Dracula" by "Bram Stoker" in the sheet
- **THEN** the book shows the title "Dracula", the author "Bram Stoker" and the candidate's cover

#### Scenario: No metadata plugin enabled
- **WHEN** every plugin that declares `metadata` is disabled and the user opens a book's actions
- **THEN** the actions do not offer "Find details online"

#### Scenario: Candidate sheet is accessible
- **WHEN** a screen reader traverses the candidate sheet at 200% text size
- **THEN** each candidate is one button announcing its title, author, year and plugin name with a 44 pt target
