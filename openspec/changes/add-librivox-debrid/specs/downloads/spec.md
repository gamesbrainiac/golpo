# Spec Delta

## ADDED Requirements

### Requirement: SHA-1 verification
When a descriptor file carries `sha1`, the manager SHALL compute the SHA-1 of the transferred bytes in the same pass as any SHA-256, after the length check, and treat a difference exactly like a SHA-256 mismatch: discard the file, retry it once, then fail the entry with "File failed verification". A refreshed descriptor SHALL be accepted only if each file's `sha1` is equal to the stored one, or both are absent.

#### Scenario: SHA-1 matches
- **WHEN** a file completes with the expected size and SHA-1
- **THEN** it is marked verified and the next file starts

#### Scenario: SHA-1 mismatch
- **WHEN** the SHA-1 differs twice in a row
- **THEN** the file is deleted and the entry shows "Needs attention: File failed verification" with Retry

#### Scenario: Refresh changes a SHA-1
- **WHEN** a refreshed descriptor gives a different `sha1` for a file
- **THEN** it is rejected and the entry shows "Needs attention: The store changed this download"

### Requirement: Waiting while a source prepares a download
When the first `getDownload` of a title fails with `rate-limited` and a `retryAfterSeconds`, the download step SHALL show "Preparing download" on the book screen with a Cancel action and SHALL call `getDownload` again after that many seconds (at least 10 and at most 120), until it gets a descriptor, another failure, a Cancel, or 30 minutes have passed since the first call. After 30 minutes it SHALL show "This is taking longer than usual" with "Try again". The waiting SHALL stop while the app is not running and SHALL NOT resume by itself after a restart; tapping Download again starts it anew. No entry is queued until a descriptor is accepted.

#### Scenario: Provider ready after two waits
- **WHEN** `getDownload` fails twice with `rate-limited` and `retryAfterSeconds` 30 and then returns a descriptor
- **THEN** the book screen shows "Preparing download" for about a minute and then "Added to downloads"

#### Scenario: Cancel while preparing
- **WHEN** the user taps Cancel while "Preparing download" is shown
- **THEN** no further `getDownload` call is made and the Download action is offered again

#### Scenario: Preparing takes too long
- **WHEN** `getDownload` keeps failing with `rate-limited` for 30 minutes
- **THEN** the book screen shows "This is taking longer than usual" with "Try again"

#### Scenario: Rate limit without a retry time
- **WHEN** the first `getDownload` fails with `rate-limited` and no `retryAfterSeconds`
- **THEN** the download step ends as it does today, with "Download will retry" and "Download now"

#### Scenario: Preparing is announced
- **WHEN** the book screen enters "Preparing download"
- **THEN** a screen reader hears "Preparing download" once as a polite announcement, and Cancel is a 44 pt button

### Requirement: Settings fix for a plugin without an account
When `getDownload` fails with `auth-required` for a plugin that does not declare the `account` capability, at the first request or at a refresh, the host SHALL show "Check this plugin's settings" with the action "Plugin settings", which opens that plugin's detail screen, instead of "Sign in".

#### Scenario: First download with a bad key
- **WHEN** the LibriVox plugin's `getDownload` fails with `auth-required`
- **THEN** the book screen shows "Check this plugin's settings" and "Plugin settings" opens the LibriVox detail screen

#### Scenario: Refresh with a key that was revoked
- **WHEN** a descriptor refresh of a LibriVox entry fails with `auth-required`
- **THEN** the entry shows "Needs attention: Check this plugin's settings" with the action "Plugin settings"
