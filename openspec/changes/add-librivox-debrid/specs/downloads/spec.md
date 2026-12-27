# Spec Delta

## ADDED Requirements

### Requirement: Waiting while a source prepares a download
When the first `getDownload` of a title fails with `rate-limited` and a `retryAfterSeconds`, the download step SHALL show "Preparing download" with Cancel, and SHALL create a download entry in the state `preparing` (requirement "A preparing download is a Downloads entry"). It SHALL call `getDownload` again after that many seconds, clamped to 10 to 120, until a descriptor, another failure, Cancel, or 30 minutes since the first call. The entry has no files until a descriptor is accepted. After a restart the waiting SHALL resume by itself for every entry still in the state `preparing` (owner request of 2026-12-25; this replaces the earlier rule that nothing resumed).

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

#### Scenario: Preparing resumes after a restart
- **WHEN** the app is closed while a download is preparing and opened again
- **THEN** the entry is shown as preparing and one `getDownload` call is made for that title at once, without a tap

#### Scenario: Preparing is announced
- **WHEN** the book screen enters "Preparing download"
- **THEN** a screen reader hears "Preparing download" once as a polite announcement, and Cancel is a 44 pt button

### Requirement: A preparing download is a Downloads entry
A download in the state `preparing` SHALL appear in the Downloads tab's Active section and on the plugin book screen, from the first preparing answer until its descriptor is accepted, Cancel, or a failure. It SHALL show the title, the status "Preparing download", one detail line, the time waited ("Waiting less than a minute" or "Waiting {m} min"), a progress bar (determinate when the progress is known, else indeterminate) and Cancel. The detail line SHALL be exactly one of these host sentences, filled only from the validated preparing detail (plugin-host-api "Preparing detail of a download answer"): "Sent to {provider}. Preparing: {n}%"; "Sent to {provider}. Stopped at {n}%: nobody is sharing the rest of the files right now." (stage `queued` with a progress above 0; without a kept provider "{plugin name} is preparing this download." replaces "Sent to {provider}."); "Sent to {provider}. Waiting in its queue." (stage `queued`, no progress); "Sent to {provider}. Almost ready." (stage `finalising`); "Sent to {provider}. Waiting for it to prepare the files." (any other case with a provider); "{plugin name} is preparing this download." or "{plugin name} is preparing this download: {n}%" (no provider kept); and, while the device is offline, "Offline. Golpo will check again when you are back online." The percent {n} is the progress times 100, rounded down, at most 99. When a provider is named and the percent has been the same for 5 minutes, at any stage and also across a restart, the entry and the book screen SHALL, while the device is online, add "Nothing has changed for a while. You can keep waiting, cancel, or change where {plugin name} downloads from in its settings." and a "Plugin settings" button beside Cancel; polling SHALL go on within the same limits, and the app SHALL NOT change a setting or the route by itself. The entry SHALL update at each poll and SHALL NOT depend on the book screen being open. It SHALL be kept in the download queue store with no schema change, and when a descriptor is accepted the same entry (same id and book id) SHALL become `queued` with its files, so the title is never listed twice. No `getDownload` call SHALL be made while the device is offline; the first poll SHALL follow at once when it is online again. Polls SHALL be made on any network, whatever the "Wi-Fi only" setting; the file transfer that follows obeys it as today. Polling runs only while the app process runs; when the process is gone, the provider keeps preparing and the app resumes polling when opened. After 30 minutes from the first preparing answer the entry SHALL need attention with "This is taking longer than usual", "Try again", "Plugin settings" and "Remove"; "Try again" SHALL return it to `preparing` with a new 30 minutes. A later failure while preparing SHALL turn the entry into needs attention with the fixes of requirement "Fixes for a plugin without an account". Cancel SHALL remove the entry and make no further call. A preparing entry SHALL be neither counted nor named in any download notification, and no plugin-supplied text SHALL appear in a notification.

#### Scenario: Preparing entry with the provider's progress
- **WHEN** the LibriVox plugin's `getDownload` answers preparing with provider "Premiumize" and progress 0.42
- **THEN** the Downloads tab's Active section shows the title with "Preparing download", "Sent to Premiumize. Preparing: 42%", a progress bar at 42%, "Waiting less than a minute" and "Cancel"

#### Scenario: Preparing entry without progress
- **WHEN** the LibriVox plugin's `getDownload` answers preparing with provider "TorBox" and no progress or stage
- **THEN** the Downloads entry shows "Sent to TorBox. Waiting for it to prepare the files." and an indeterminate progress bar

#### Scenario: Fetch stopped part way at the provider
- **WHEN** the LibriVox plugin's `getDownload` answers preparing with provider "TorBox", progress 0.936 and stage "queued"
- **THEN** the Downloads entry shows "Sent to TorBox. Stopped at 93%: nobody is sharing the rest of the files right now.", a progress bar at 93% and "Cancel", and no "Plugin settings"

#### Scenario: Plugin settings offered after a standstill
- **WHEN** the percent of a preparing entry has not changed for 5 minutes
- **THEN** the entry says "Nothing has changed for a while. You can keep waiting, cancel, or change where LibriVox downloads from in its settings." and offers "Cancel" and "Plugin settings", and `getDownload` is still called every 30 seconds

#### Scenario: Preparing entry without a provider name
- **WHEN** the LibriVox plugin's `getDownload` answers preparing with no preparing detail
- **THEN** the Downloads entry shows "LibriVox is preparing this download."

#### Scenario: Preparing entry updates at each poll
- **WHEN** a preparing entry shows 42% and the next `getDownload` answers progress 0.6
- **THEN** the entry shows "Sent to Premiumize. Preparing: 60%"

#### Scenario: Leaving the book screen keeps the entry
- **WHEN** the user leaves the book screen while the download is preparing
- **THEN** the Downloads entry stays and `getDownload` is still called every 30 seconds

#### Scenario: Cancel a preparing entry in Downloads
- **WHEN** the user taps "Cancel" on a preparing entry in the Downloads tab
- **THEN** the entry is removed and no further `getDownload` call is made

#### Scenario: Preparing becomes downloading without a duplicate
- **WHEN** a preparing entry's next `getDownload` returns a descriptor the host accepts
- **THEN** the same entry, with the same id and book id, becomes queued with its files, and the queue holds one entry for that title

#### Scenario: Second Download tap while preparing
- **WHEN** the user taps "Download" again for a title whose download is preparing
- **THEN** no second entry is created and no second poll starts

#### Scenario: Cap passed while the app was closed
- **WHEN** the app is opened more than 30 minutes after the first preparing answer and `getDownload` still answers preparing
- **THEN** exactly one `getDownload` call is made and the entry needs attention with "This is taking longer than usual", "Try again", "Plugin settings" and "Remove"

#### Scenario: Try again after the cap
- **WHEN** the user taps "Try again" on an entry that shows "This is taking longer than usual"
- **THEN** the entry is preparing again, `getDownload` is called at once, and the 30 minutes start again

#### Scenario: Failure while preparing
- **WHEN** a preparing entry's next `getDownload` fails with `network`
- **THEN** the entry needs attention with "Try again" and "Plugin settings"

#### Scenario: Preparing while offline
- **WHEN** the device goes offline while a download is preparing
- **THEN** no `getDownload` call is made, the entry shows "Offline. Golpo will check again when you are back online.", and one call is made as soon as the device is online

#### Scenario: Preparing with Wi-Fi only on cellular
- **WHEN** "Wi-Fi only" is on, the device is on cellular, and a download is preparing
- **THEN** `getDownload` is still called at each poll, and once the descriptor is accepted the entry waits for Wi-Fi

#### Scenario: Preparing entry not in notifications
- **WHEN** one download is preparing and another is transferring
- **THEN** the queue-summary notification names only the transferring title, counts nothing for the preparing one, and contains no provider name

### Requirement: Fixes for a plugin without an account
For a plugin that does not declare the `account` capability, a `getDownload` failure at the first request or at a refresh SHALL be shown with host text and fixes as follows: `auth-required` as "Check this plugin's settings" with "Plugin settings"; `not-entitled` as "<plugin name> could not prepare this download. Its activity log says why." with "Try again" and "Plugin settings"; `network` as "<plugin name> could not be reached. Try again." with "Try again" and "Plugin settings", never the store text "You own this title. Download will retry.", because such a plugin has no account and the listener owns nothing through it. Plugins with the `account` capability keep their existing texts and fixes. "Plugin settings" SHALL open that plugin's detail screen. A first-request `not-entitled` failure whose reason is `not-found` SHALL instead be shown as "This title is not available from <plugin name> right now." with neither "Try again" nor "Plugin settings", and the Download action stays offered; no plugin text is shown (owner request of 2026-12-25, from REF-733).

#### Scenario: First download with a bad key
- **WHEN** the LibriVox plugin's `getDownload` fails with `auth-required`
- **THEN** the book screen shows "Check this plugin's settings" and "Plugin settings" opens the LibriVox detail screen

#### Scenario: Provider cannot prepare the download
- **WHEN** the LibriVox plugin's `getDownload` fails with `not-entitled`
- **THEN** the book screen shows "LibriVox could not prepare this download. Its activity log says why." with "Try again" and "Plugin settings"

#### Scenario: Provider cannot be reached
- **WHEN** the LibriVox plugin's `getDownload` fails with `network`
- **THEN** the book screen shows "LibriVox could not be reached. Try again." with "Try again" and "Plugin settings"

#### Scenario: Recording not available from the plugin
- **WHEN** the LibriVox plugin's first `getDownload` fails with `not-entitled` and reason `not-found`
- **THEN** the book screen shows "This title is not available from LibriVox right now." with no "Plugin settings" and no "Try again", and offers "Download" again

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
