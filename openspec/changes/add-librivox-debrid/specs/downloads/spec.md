# Spec Delta

## ADDED Requirements

### Requirement: Waiting while a source prepares a download
When the first `getDownload` of a title fails with `rate-limited` and a `retryAfterSeconds`, the download step SHALL show "Preparing download" with Cancel. It SHALL call `getDownload` again after that many seconds, clamped to 10 to 120, until a descriptor, another failure, Cancel, or 30 minutes since the first call. No entry is queued before a descriptor is accepted. The waiting SHALL NOT resume by itself after a restart.

#### Scenario: Provider ready after two waits
- **WHEN** `getDownload` fails twice with `rate-limited` and `retryAfterSeconds` 30 and then returns a descriptor
- **THEN** the book screen shows "Preparing download" for about a minute and then "Added to downloads"

#### Scenario: Cancel while preparing
- **WHEN** the user taps Cancel while "Preparing download" is shown
- **THEN** no further `getDownload` call is made and the Download action is offered again

#### Scenario: Preparing takes too long
- **WHEN** `getDownload` keeps failing with `rate-limited` for 30 minutes
- **THEN** the book screen shows "This is taking longer than usual" with "Try again" and "Plugin settings"

#### Scenario: Rate limit without a retry time
- **WHEN** the first `getDownload` fails with `rate-limited` and no `retryAfterSeconds`
- **THEN** the download step ends as it does today, with "Download will retry" and "Download now"

#### Scenario: No waiting after a restart
- **WHEN** the app is closed while "Preparing download" is shown and opened again
- **THEN** no `getDownload` call is made for that title until the user taps Download

#### Scenario: Preparing is announced
- **WHEN** the book screen enters "Preparing download"
- **THEN** a screen reader hears "Preparing download" once as a polite announcement, and Cancel is a 44 pt button

### Requirement: Fixes for a plugin without an account
For a plugin that does not declare the `account` capability, a `getDownload` failure at the first request or at a refresh SHALL be shown with host text and fixes as follows: `auth-required` as "Check this plugin's settings" with "Plugin settings"; `not-entitled` as "<plugin name> could not prepare this download. Its activity log says why." with "Try again" and "Plugin settings"; `network` as "<plugin name> could not be reached. Try again." with "Try again" and "Plugin settings", never the store text "You own this title. Download will retry.", because such a plugin has no account and the listener owns nothing through it. Plugins with the `account` capability keep their existing texts and fixes. "Plugin settings" SHALL open that plugin's detail screen.

#### Scenario: First download with a bad key
- **WHEN** the LibriVox plugin's `getDownload` fails with `auth-required`
- **THEN** the book screen shows "Check this plugin's settings" and "Plugin settings" opens the LibriVox detail screen

#### Scenario: Provider cannot prepare the download
- **WHEN** the LibriVox plugin's `getDownload` fails with `not-entitled`
- **THEN** the book screen shows "LibriVox could not prepare this download. Its activity log says why." with "Try again" and "Plugin settings"

#### Scenario: Provider cannot be reached
- **WHEN** the LibriVox plugin's `getDownload` fails with `network`
- **THEN** the book screen shows "LibriVox could not be reached. Try again." with "Try again" and "Plugin settings"

#### Scenario: Refresh with a key that was revoked
- **WHEN** a descriptor refresh of a LibriVox entry fails with `auth-required`
- **THEN** the entry shows "Needs attention: Check this plugin's settings" with the action "Plugin settings"

### Requirement: Files whose address carries a secret
When an accepted descriptor file's URL contains a value registered as a secret of the plugin, the host SHALL transfer that file with an allowlist narrowed to the plugin's patterns under the URL's own registrable domain. A redirect to any other host SHALL be refused before a request is sent to it. Such a URL SHALL be held only in memory and in the platform engine's request store, and SHALL be deleted from them at hand-off, cancel, failure, pause and plugin removal as each store already does.

#### Scenario: Redirect off the provider's hosts refused
- **WHEN** a file URL on `nexus-1.weur.tb-cdn.st` carrying the registered key redirects to `archive.org`
- **THEN** the hop is refused with `domain-not-allowed`, no request reaches `archive.org`, and the file fails as for any refused redirect

#### Scenario: Redirect within the provider's hosts followed
- **WHEN** such a URL redirects to `nexus-2.weur.tb-cdn.st`
- **THEN** the hop is followed

#### Scenario: Link gone after hand-off
- **WHEN** a download whose file URLs carry a token is handed to the library
- **THEN** no URL of it remains in the manager's memory, in the Android request store or in the iOS journal

#### Scenario: Link gone after cancel and plugin removal
- **WHEN** such a download is cancelled, or its plugin is removed while it runs
- **THEN** no URL of it remains in the manager's memory or in the Android request store

### Requirement: Tokens in addresses never reach logs or screens
No log line of the Dart, Android or iOS transfer engines, no plugin activity log entry or export, no Downloads tab text or screen-reader label, and no backup export SHALL contain the query values of a descriptor file URL.

#### Scenario: Token absent everywhere
- **WHEN** a download whose file URL has `token=<sentinel>` succeeds, fails with 403, meets a refused redirect, and fails
- **THEN** the sentinel appears in none of the three engines' logs, the plugin activity log, its export, the Downloads tab texts and labels, or a backup made afterwards

### Requirement: A refresh that moves a file to another domain
When a refreshed descriptor is accepted and a file's URL now has a different registrable domain from the one its partial bytes came from, the manager SHALL discard that file's partial bytes and validators and start it from byte 0. Files already complete SHALL be kept.

#### Scenario: Route changed mid-download
- **WHEN** file 5 is half downloaded from `archive.org` and a refresh gives it a URL on `energycdn.com`
- **THEN** file 5 starts again from byte 0, and files 1 to 4 stay complete
