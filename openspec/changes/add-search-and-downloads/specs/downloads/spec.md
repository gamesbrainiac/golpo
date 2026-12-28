# Spec Delta

## Purpose

Defines the download manager and the Downloads tab: how a validated plugin download descriptor becomes audio files in the library, safely, resumably and in the background, with clear status and control for the user.

## ADDED Requirements

### Requirement: Persistent download queue
The manager SHALL accept a validated descriptor for a plugin title, create one download entry per title with its files in order, persist it before any transfer starts, and process entries in the order added. Adding a title that already has an active, queued or paused entry SHALL return the existing entry instead of creating another.

#### Scenario: Enqueue persists first
- **WHEN** a descriptor with 12 files is enqueued
- **THEN** the entry and its 12 file rows are stored before the first byte is requested

#### Scenario: Duplicate enqueue is merged
- **WHEN** the same plugin title is enqueued while it is queued
- **THEN** no second entry is created and the user is told "Already in downloads"

#### Scenario: Order is first in, first out
- **WHEN** three titles are enqueued while the queue is full
- **THEN** they start in the order they were added as slots free

#### Scenario: Descriptor limits
- **WHEN** a descriptor has more than 500 files, a file over 4 GB, or a total over 20 GB
- **THEN** the manager rejects it as `invalid-descriptor` before storing anything

### Requirement: Download kinds and hand-off
Each entry SHALL have a kind, `audiobook` or `text`, and a book id assigned when it is enqueued. A hand-off handler per kind SHALL receive the finished files. A listening position reached before the hand-off SHALL NOT be promised to survive: it is stored only once the book is in the library (owner decision of 2026-12-22). Text entries SHALL appear only in the Downloads tab, with no progress notification, Live Activity, finished notification or Play action.

#### Scenario: Book id assigned at enqueue
- **WHEN** an audiobook is enqueued and played from its first file
- **THEN** the library book created at hand-off has the same id

#### Scenario: Text entries are quiet
- **WHEN** a text entry downloads in the background
- **THEN** only the Downloads tab shows it and no notification or Live Activity is posted

### Requirement: Concurrency limit
The manager SHALL run at most 2 titles at once and transfer the files of one title one at a time in order, so earlier files complete first. Additional entries SHALL show "Waiting" until a slot frees.

#### Scenario: Slots are bounded
- **WHEN** five titles are enqueued
- **THEN** two are active and three are queued

#### Scenario: Files in order
- **WHEN** a title has 12 files
- **THEN** file 2 starts only after file 1 is complete

#### Scenario: Slot frees on completion
- **WHEN** an active title finishes
- **THEN** the oldest queued title starts

#### Scenario: Paused titles do not hold slots
- **WHEN** an active title is paused
- **THEN** its slot is given to the next waiting title

### Requirement: Pause, resume, cancel and retry
The user SHALL be able to pause, resume, cancel and retry each entry. Pause SHALL stop transfer while keeping partial data; resume SHALL continue from it; cancel SHALL stop, delete all partial and decrypted data and keys and remove the entry after confirmation; retry SHALL restart a failed entry from its last verified file.

#### Scenario: Pause keeps progress
- **WHEN** the user pauses a download at 40%
- **THEN** transfer stops and the entry shows "Paused" at 40% with "Resume"

#### Scenario: Resume continues
- **WHEN** the user resumes it
- **THEN** it continues from the saved offset, not from zero

#### Scenario: Cancel asks first
- **WHEN** the user taps "Cancel download"
- **THEN** a confirmation names the title and data is deleted only after the user confirms

#### Scenario: Retry after failure
- **WHEN** a failed entry is retried and files 1 to 3 were already verified
- **THEN** only file 4 onward is transferred

#### Scenario: Controls are accessible
- **WHEN** a screen reader focuses an entry's controls
- **THEN** each has a label naming action and title, for example "Pause Dracula", and a 44 pt target

### Requirement: Resumable range transfers
The manager SHALL download each file to a temporary part file in app-private storage using HTTP range requests, resuming from the part file's length after any interruption, and SHALL validate the server's validators (`ETag` or `Last-Modified`) with `If-Range`. If the server ignores the range or the validator changed, the file SHALL restart from zero.

#### Scenario: Resume after network drop
- **WHEN** the connection drops at 60 MB of a 100 MB file and returns
- **THEN** the next request asks for bytes from 60 MB and the file completes with 100 MB

#### Scenario: Server ignores range
- **WHEN** a resume request returns status 200 with the whole body
- **THEN** the part file is truncated and the transfer restarts from zero

#### Scenario: File changed on the server
- **WHEN** the validator no longer matches on resume
- **THEN** the part file is discarded and the file restarts from zero

#### Scenario: Retry with backoff
- **WHEN** a transfer fails with a transient network error
- **THEN** the manager retries up to 5 times with exponential backoff before showing "Needs attention"

### Requirement: Size and checksum verification
When a file completes, the manager SHALL verify its byte length equals the descriptor's `sizeBytes` and, when `sha256` is present, that the SHA-256 of the transferred bytes matches. A transfer exceeding `sizeBytes` SHALL be aborted. A mismatch SHALL discard the file, retry it once, and then fail the entry with "File failed verification".

#### Scenario: Checksum matches
- **WHEN** a file completes with the expected size and hash
- **THEN** it is marked verified and the next file starts

#### Scenario: Checksum mismatch
- **WHEN** the hash differs twice in a row
- **THEN** the file is deleted and the entry shows "Needs attention: File failed verification" with Retry

#### Scenario: Server sends too much
- **WHEN** a response body exceeds the declared size
- **THEN** the transfer is aborted at the declared size plus one byte and the file is discarded

#### Scenario: Server sends too little
- **WHEN** the connection closes cleanly before the declared size
- **THEN** the file is treated as interrupted and resumed, not marked complete

### Requirement: Host-side decryption
When the descriptor carries a content key, the manager SHALL decrypt each file with its own implementation of the declared standard cipher, write plain audio through a temporary file, and move it into place only after decryption succeeds. Keys SHALL be held only in secure storage scoped to that download, never logged, and deleted when the download completes or is cancelled.

#### Scenario: Encrypted file decrypts
- **WHEN** a file is downloaded for a descriptor with `aes-256-ctr` and a valid key and IV
- **THEN** the library receives plain audio that matches the fixture plaintext

#### Scenario: Authenticated cipher failure
- **WHEN** an `aes-256-gcm` file fails tag verification
- **THEN** the output is deleted and the entry shows "Needs attention: Could not unlock this file"

#### Scenario: Key removed after use
- **WHEN** the download completes or is cancelled
- **THEN** the key is no longer in secure storage

#### Scenario: Plain descriptor
- **WHEN** the descriptor has no content key
- **THEN** no decryption step runs and the verified file is moved into place

#### Scenario: Key not in logs
- **WHEN** any entry, notification or log is produced for the download
- **THEN** none contains key or IV bytes

### Requirement: Expired and refused links
Before starting or resuming a file, and on a 401, 403 or 410 response, the manager SHALL refresh the descriptor with `getDownload` if `expiresAt` has passed or is within 60 seconds. A refreshed descriptor SHALL be accepted only if it lists the same files in the same order with equal sizes and hashes. At most 3 refreshes SHALL be attempted per entry per run.

#### Scenario: Expired before resume
- **WHEN** a paused download is resumed after `expiresAt`
- **THEN** `getDownload` is called first and the transfer continues from the saved offset with the new URL

#### Scenario: Link rejected mid-transfer
- **WHEN** a request returns 403 before `expiresAt`
- **THEN** the manager refreshes once and retries, and shows "Needs attention" if refresh also fails

#### Scenario: Refresh changes the files
- **WHEN** the refreshed descriptor lists different sizes or a different file count
- **THEN** it is rejected, partial data is kept, and the entry shows "Needs attention: The store changed this download"

#### Scenario: Refresh needs sign-in
- **WHEN** `getDownload` rejects with `auth-required`
- **THEN** the entry moves to "Needs attention" with the action "Sign in"

#### Scenario: Refresh returns not-entitled
- **WHEN** `getDownload` rejects with `not-entitled`
- **THEN** the entry shows "Needs attention: Not available on this account" and does not retry on its own

### Requirement: Transfer network security
Every transfer request and redirect SHALL use HTTPS to a host on the plugin's declared allowlist and to an address that is not loopback, link-local, private or multicast, with at most 5 redirects. Descriptor headers SHALL be sent only to the file's own host and never persisted outside secure storage. The host chooses all file names and locations; plugin-supplied names SHALL never become paths.

#### Scenario: Redirect off allowlist
- **WHEN** a file URL redirects to a domain the plugin did not declare
- **THEN** the redirect is not followed and the entry shows "Needs attention: Blocked an unsafe link"

#### Scenario: Private address refused
- **WHEN** an allowlisted host name resolves to a private address
- **THEN** no connection is made to it

#### Scenario: Headers stay on their host
- **WHEN** a redirect crosses to another allowlisted host
- **THEN** descriptor headers such as Authorization are not sent to the new host

#### Scenario: Hostile file name
- **WHEN** a descriptor or response suggests the name `../../library.db`
- **THEN** the file is stored under a host-generated name inside the downloads directory

### Requirement: Network policy
The manager SHALL transfer only on Wi-Fi (or other unmetered connections) by default, with a global setting "Download over Wi-Fi only" and a per-plugin override of "Use global setting", "Wi-Fi only" or "Any network". Entries blocked by policy SHALL show "Waiting for Wi-Fi" and start when an allowed network appears. Losing the allowed network mid-transfer SHALL pause, not fail, the entry.

#### Scenario: Cellular blocks start
- **WHEN** a download is enqueued on cellular with Wi-Fi only on
- **THEN** it shows "Waiting for Wi-Fi" and no transfer starts

#### Scenario: Wi-Fi arrives
- **WHEN** the device joins Wi-Fi
- **THEN** waiting entries start without user action

#### Scenario: Per-plugin override
- **WHEN** the global setting is Wi-Fi only and a plugin is set to "Any network"
- **THEN** that plugin's downloads proceed on cellular

#### Scenario: Wi-Fi lost mid-file
- **WHEN** Wi-Fi drops during a Wi-Fi only download
- **THEN** the partial data is kept and the entry shows "Waiting for Wi-Fi"

#### Scenario: One-off override
- **WHEN** the user taps "Download now on cellular" on a waiting entry
- **THEN** that entry proceeds on cellular once without changing settings

#### Scenario: Offline
- **WHEN** the device has no connectivity
- **THEN** entries show "Waiting for network" and no plugin call is made

### Requirement: Background transfer and notifications
Transfers SHALL continue while the app is in the background on iOS and Android. A system notification SHALL show progress while downloading (Android foreground service) and SHALL announce completion and the need for attention on both platforms, with the title and without sensitive data. If notification permission is denied the downloads SHALL still run.

#### Scenario: Backgrounded app continues
- **WHEN** the user leaves the app during a download
- **THEN** transfer continues and the notification shows percent and title

#### Scenario: Completion notification
- **WHEN** a book finishes while the app is in the background
- **THEN** a notification "Dracula is ready" opens the book when tapped

#### Scenario: Attention notification
- **WHEN** an entry needs the user (sign-in, storage, verification)
- **THEN** one notification states the reason and tapping its body opens the Downloads tab

#### Scenario: Permission denied
- **WHEN** notification permission is denied
- **THEN** downloads continue and the Downloads tab shows a one-line "Notifications are off" hint

#### Scenario: Notification is labelled
- **WHEN** a screen reader reads the notification actions
- **THEN** each action has a text label such as "Pause Dracula"

### Requirement: Android download progress notification
On Android an ongoing notification SHALL show one summary of the whole queue, never one per file: current title, percent, bytes done of total, time left, and the number queued, with actions "Pause" and "Cancel". It SHALL run as a foreground service while transfers are active and disappear when the queue is empty.

#### Scenario: Summary content
- **GIVEN** Android with "Dracula" at 42% (210 MB of 500 MB, 12 minutes left) and 2 queued
- **WHEN** the notification is shown
- **THEN** it shows "Dracula", 42%, "210 MB of 500 MB", "12 min left" and "2 queued"

#### Scenario: One notification for many files
- **GIVEN** a 12-file title and two queued titles
- **WHEN** files complete one after another
- **THEN** a single notification is updated and none is added

#### Scenario: Pause from the notification
- **GIVEN** the notification is shown and the app is in the background
- **WHEN** the user taps "Pause"
- **THEN** all active transfers pause and the action becomes "Resume"

#### Scenario: Cancel from the notification asks first
- **GIVEN** the notification is shown
- **WHEN** the user taps "Cancel"
- **THEN** the app opens a confirmation before anything is cancelled

#### Scenario: Queue empties
- **GIVEN** the last title finishes
- **WHEN** no entry remains active or queued
- **THEN** the progress notification is removed and the service stops

### Requirement: iOS download Live Activity
On iOS a Live Activity SHALL show the current download's title, progress and queued count on the lock screen and in the Dynamic Island, and SHALL end when the queue empties. While the app is suspended it MAY change only at file boundaries. When Live Activities are disabled or unsupported no progress surface SHALL be shown and downloads SHALL continue.

#### Scenario: Lock screen and island
- **GIVEN** iOS and a download started in the app
- **WHEN** the device is locked
- **THEN** the lock screen shows the title, a progress bar, percent and "2 queued", and the Dynamic Island shows compact progress

#### Scenario: Activity ends
- **GIVEN** the Live Activity is shown
- **WHEN** the queue empties
- **THEN** the activity shows the last finished title for a few seconds, then ends, and the finished notification is the only trace

#### Scenario: Live Activities disabled
- **GIVEN** the user disabled Live Activities for Golpo
- **WHEN** a download starts
- **THEN** no Live Activity is requested and downloads run normally

#### Scenario: Suspended app
- **GIVEN** the app is suspended during a multi-file download
- **WHEN** a file completes and the system wakes the app
- **THEN** the activity updates to the new progress and does not change between file completions

### Requirement: Dynamic Island presentations
On devices with a Dynamic Island the download Live Activity SHALL provide compact, minimal and expanded presentations. Compact shows the Golpo mark and a progress ring with percent; minimal shows the progress ring only; expanded shows title, queued count, progress bar, bytes and time left. On iOS 17 and later the expanded presentation SHALL offer Pause and Cancel, where Cancel opens the app's confirmation; on earlier versions it SHALL show no buttons.

#### Scenario: Compact presentation
- **GIVEN** a download at 64% and no other live activity
- **WHEN** the user leaves the app
- **THEN** the island shows the Golpo mark on the leading side and a progress ring with "64%" on the trailing side

#### Scenario: Minimal presentation
- **GIVEN** another app also has a live activity
- **WHEN** both are active
- **THEN** Golpo's activity shows only the progress ring

#### Scenario: Expanded presentation with actions
- **GIVEN** iOS 17 or later
- **WHEN** the user touches and holds the island
- **THEN** the title, queued count, progress bar, bytes, time left, Pause and Cancel are shown
- **AND** tapping Pause pauses the download without opening the app

#### Scenario: Cancel from the island
- **GIVEN** iOS 17 or later
- **WHEN** the user taps Cancel in the expanded island
- **THEN** the app opens its cancel confirmation and nothing is cancelled before the user confirms

#### Scenario: Expanded presentation without actions
- **GIVEN** iOS 16.1 to 16.6
- **WHEN** the user touches and holds the island
- **THEN** the same information is shown with no buttons and tapping it opens the Downloads tab

#### Scenario: Download finishes
- **WHEN** a download finishes while the activity is shown
- **THEN** the island briefly expands with the title, "ready to play" and a Play action on iOS 17 or later

#### Scenario: Screen reader
- **WHEN** a screen reader user focuses the island
- **THEN** it announces the title, percent complete and the available actions

#### Scenario: Device without a Dynamic Island
- **WHEN** a download runs on an iPhone without a Dynamic Island
- **THEN** only the lock screen presentation is used

#### Scenario: Update budget exhausted or time limit reached
- **GIVEN** the system stops updating or ends the activity
- **WHEN** the app is opened again
- **THEN** the Downloads tab shows true progress and a new activity starts if the queue is active

### Requirement: Download finished and needs-attention notifications
When a title is finished the system SHALL notify "Dracula is ready" with a "Play" action that starts playback. When an entry needs attention it SHALL notify the reason with one action that deep-links to the fix, such as "Sign in" opening the plugin sign-in. Several finished titles SHALL be coalesced, and lock-screen content SHALL be titles only.

#### Scenario: Play from the notification
- **GIVEN** a book finished while the app is in the background
- **WHEN** the user taps "Play"
- **THEN** the book starts playing and the notification is dismissed

#### Scenario: Attention action deep-links
- **GIVEN** an entry needs sign-in for plugin "LibriVox"
- **WHEN** the user taps "Sign in" on the notification
- **THEN** the plugin sign-in screen opens and the entries resume after success

#### Scenario: Other fixes
- **GIVEN** an entry stopped for low storage
- **WHEN** the user taps "Manage storage" on the notification
- **THEN** the storage management screen opens

#### Scenario: Finished downloads are grouped
- **GIVEN** five titles finish within a few minutes
- **WHEN** the notifications are shown
- **THEN** one group summary "5 audiobooks are ready" is shown with the titles listed and no sound for the later ones

#### Scenario: Attention notifications are coalesced
- **GIVEN** three entries need the same plugin sign-in
- **WHEN** the notification is shown
- **THEN** one notification covers all three with one "Sign in" action

#### Scenario: No private content on the lock screen
- **GIVEN** the device is locked
- **WHEN** any download notification or Live Activity is shown
- **THEN** it contains titles and counts only and never an account name, email or plugin message

#### Scenario: Offline action
- **GIVEN** the device is offline
- **WHEN** the user taps "Play" on a finished notification
- **THEN** the downloaded book plays from the device

### Requirement: Download notification settings
The system SHALL own three notification types, "Download progress", "Download finished" and "Needs attention", each with its own switch in Settings and its own Android channel. On iOS the permission SHALL be requested the first time a download starts, not at launch. A type turned off SHALL produce no notification or Live Activity.

#### Scenario: Three switches
- **WHEN** the user opens notification settings
- **THEN** switches for "Download progress", "Download finished" and "Needs attention" are shown, each on by default

#### Scenario: One channel per type
- **GIVEN** Android 8 or later
- **WHEN** the first download starts
- **THEN** channels "Download progress" (low importance), "Download finished" and "Needs attention" exist and each type posts only to its own

#### Scenario: Progress type off
- **GIVEN** "Download progress" is off
- **WHEN** a download runs in the background
- **THEN** no progress notification or Live Activity is shown, and finished and attention notifications still follow their switches

#### Scenario: Android foreground requirement
- **GIVEN** Android and "Download progress" is off
- **WHEN** a download runs in the background
- **THEN** the foreground service still keeps the transfer alive with a minimal system-required notification

#### Scenario: iOS asks at first download
- **GIVEN** iOS and permission never requested
- **WHEN** the user starts the first download
- **THEN** the permission prompt is shown once and not at launch

#### Scenario: Permission denied shows the settings link
- **GIVEN** notification permission is denied
- **WHEN** the Downloads tab opens
- **THEN** the "Notifications are off" hint is shown with a link to system settings

#### Scenario: Notification actions are accessible
- **GIVEN** a screen reader is on
- **WHEN** a download notification and its actions are inspected
- **THEN** content reads as one sentence and actions read "Pause Dracula", "Cancel Dracula", "Play Dracula" and "Sign in to continue Dracula"

### Requirement: Survival of restart and process death
The manager SHALL persist state so that after app restart, process death, reboot or crash, entries resume from their last durable byte without duplicate or lost files, and entries that were active resume automatically when allowed by network and storage policy. A user who force-quits on iOS SHALL see downloads resume at next launch.

#### Scenario: Process killed mid-file
- **WHEN** the process dies at 60 MB of a file and the app launches again
- **THEN** the manager reconciles the part file length and continues from there

#### Scenario: Part file missing
- **WHEN** the database says a file is partial but its part file is gone
- **THEN** the file restarts from zero without failing the entry

#### Scenario: Reboot
- **WHEN** the device reboots with paused and active entries
- **THEN** paused entries stay paused and active ones resume when allowed

#### Scenario: Native finish while app was dead
- **WHEN** the system finished a file transfer while the app process was not running
- **THEN** on next start the file is verified, decrypted and recorded exactly once

### Requirement: Storage checks
Before starting an entry the manager SHALL require free space of the remaining bytes plus a 10% margin, SHALL re-check before each file, and SHALL pause with "Needs attention: Not enough storage" showing the amount needed when space runs out mid-transfer, without deleting partial data. It SHALL resume automatically when enough space is available.

#### Scenario: Not enough space to start
- **WHEN** a 2 GB book is enqueued with 1 GB free
- **THEN** it is not started and shows "Needs 2.2 GB, 1 GB free" with "Manage storage"

#### Scenario: Space runs out mid-file
- **WHEN** a write fails because the disk is full
- **THEN** the entry pauses with the storage message and partial data is kept

#### Scenario: Space freed
- **WHEN** the user frees space and returns to the app
- **THEN** the entry resumes automatically

#### Scenario: Storage message is accessible
- **WHEN** a screen reader focuses the entry
- **THEN** it reads the shortfall in plain words, such as "Needs 1.2 gigabytes more"

#### Scenario: Space freed without leaving the app
- **GIVEN** an entry paused for storage
- **WHEN** space is freed while the app stays open and storage is checked again
- **THEN** the entry resumes automatically by the same rule that paused it

#### Scenario: Try again for an entry waiting for storage
- **GIVEN** an entry waiting for storage
- **WHEN** the user taps "Try again" beside "Manage storage"
- **THEN** free space is read again and the entry resumes if it now fits
- **AND** the action is at least 48 points and is spoken with the book's title

#### Scenario: Waiting for storage is rechecked on a timer
- **GIVEN** an entry waiting for storage
- **WHEN** space is freed without a platform announcement and the recheck interval passes
- **THEN** the entry leaves waiting by itself, and the timer stops once no entry waits for storage

#### Scenario: Free space is read again when the tab is shown
- **WHEN** the Downloads tab is shown again or the app returns to the foreground
- **THEN** free space is read again and the footer's figure and any waiting entry follow it

### Requirement: Partial data cleanup
The manager SHALL delete part files, temporary decrypted files and keys when an entry is cancelled, removed, failed beyond retry by the user's choice, or superseded, and SHALL on every launch delete orphaned part files and temporary files that belong to no entry. Cleanup SHALL never touch library files.

#### Scenario: Cancel removes everything
- **WHEN** the user cancels a half-finished book
- **THEN** its part files, temporary files and keys are deleted

#### Scenario: Orphans are swept
- **WHEN** the app starts and a part file has no entry
- **THEN** it is deleted

#### Scenario: Library files are safe
- **WHEN** cleanup runs
- **THEN** no file under the library storage root is removed

#### Scenario: Cleanup failure is tolerated
- **WHEN** a part file cannot be deleted
- **THEN** the entry is still removed and the file is retried at next launch

### Requirement: Hand-off to the library
When every file is complete and verified the manager SHALL hand the finished book to the library import entry point with the book id assigned at enqueue, an idempotency key, the ordered local files, chapters, available metadata, the plugin id as source and the canonical plugin title reference as source URL, and SHALL show the entry as "Added to library" only after the library confirms. A library failure SHALL leave the files intact and the entry in "Needs attention" with Retry.

#### Scenario: Successful hand-off
- **WHEN** the last file of a book is verified
- **THEN** `addCompletedDownload` is called once with files in order, chapter titles and the source recorded, and the entry moves to Finished

#### Scenario: Source is recorded
- **WHEN** the book appears in the library
- **THEN** its source shows the plugin name and a search for the same title shows "In your library"

#### Scenario: Hand-off fails
- **WHEN** the library rejects the import
- **THEN** the files are kept, the entry shows "Needs attention: Could not add to library" and Retry calls the entry point again

#### Scenario: Exactly once
- **WHEN** the app restarts between the last file finishing and hand-off confirmation
- **THEN** hand-off is re-run once and the library holds one copy

#### Scenario: Metadata gaps
- **WHEN** the descriptor has no chapters
- **THEN** the book is handed off with files only and the library derives chapters itself

### Requirement: Notice the same audiobook twice in one book
Golpo SHALL recognise a book whose files hold complete copies of one audiobook: the same number of chapters, the same titles in the same order and the same chapter lengths. It SHALL use only stored durations, titles and chapter times, and SHALL say nothing when it is not sure. It SHALL look at downloads, imports and books already in the library, after the library is shown.

#### Scenario: Two complete copies are recognised
- **WHEN** a download brings two M4B files of 23 h 26 min with the same 113 chapters, whose lengths differ by at most a second
- **THEN** the book is reported to hold two copies, each with its format, size and length

#### Scenario: A folder of files beside one file is recognised
- **WHEN** a book holds one file with 12 titled chapters and 12 files with the same titles and lengths
- **THEN** the book is reported to hold two copies

#### Scenario: Look-alikes are left alone
- **WHEN** a book holds two real halves of alike length, a series, files that each count "Chapter 1" to "Chapter 20" with other lengths, files cut into equal pieces, or files without chapter titles
- **THEN** nothing is reported

#### Scenario: A book from before is noticed
- **WHEN** the library already holds a book with the same audiobook twice and the app starts
- **THEN** the library shows first, and then the row of the book says that it holds two copies

### Requirement: The listener chooses which copy stays
Golpo SHALL put the notice on the book's row and detail page and the choice in the book's actions, and SHALL never open it by itself. The choice SHALL name each copy by format, size and length, offer each copy and "Keep both", and may preselect one with the reason. Nothing SHALL be removed before the listener confirms; the confirmation SHALL say how much space it frees and that it cannot be undone.

#### Scenario: The choice names the copies
- **WHEN** the listener opens "Choose a copy to keep"
- **THEN** both copies are listed with format, size and length, one is preselected with a reason, and nothing has changed

#### Scenario: Keep both is remembered
- **WHEN** the listener confirms "Keep both"
- **THEN** both copies stay, and the notice does not come back after a restart

#### Scenario: Keeping one copy frees the space of the other
- **WHEN** the listener confirms the first copy
- **THEN** the book has the length of one copy, and the files of the second are gone from the device

#### Scenario: The choice fits large text and a screen reader
- **WHEN** the choice is open at 320 points with 200% text
- **THEN** every line and button can be reached by scrolling, by keyboard and by screen reader

### Requirement: Keeping one copy keeps the listener's work
When one copy is kept, Golpo SHALL move the place, bookmarks, chapter matches, correction points and places found by listening of the other copy to the same time in the kept one. Matches made by hand SHALL win over automatic ones. All of it SHALL be one transaction, and files SHALL be removed only after it.

#### Scenario: The place and the bookmarks move
- **WHEN** the listener is 90 seconds into chapter 5 of the second copy, has a bookmark there, and keeps the first copy
- **THEN** the place and the bookmark are 90 seconds into chapter 5 of the kept copy

#### Scenario: A match made by hand wins
- **WHEN** chapter 3 is matched by hand in the removed copy and automatically in the kept one
- **THEN** the match made by hand stays

#### Scenario: Killed in the middle
- **WHEN** the app is killed while a copy is being removed
- **THEN** the next start shows either both copies unchanged or one clean copy, with no file left behind

#### Scenario: Linked files stay
- **WHEN** the removed copy is a file that Golpo plays from the listener's own folder
- **THEN** the file leaves the book, stays on the device, and the choice said so

#### Scenario: The book is playing
- **WHEN** the listener keeps one copy of the book that is playing
- **THEN** playback goes on at the same time in the kept copy

#### Scenario: The removed copy is not fetched again
- **WHEN** a copy of a downloaded book was removed and the app starts again
- **THEN** the finished download lists only the files that are left, and nothing is transferred

#### Scenario: The kept file is missing
- **WHEN** a file of the copy to keep is not on the device
- **THEN** nothing is removed, and the listener is told why

### Requirement: Play while downloading
Once the first file of a book is complete the manager SHALL expose a book source reporting per-file completeness so the player can start that file while later files transfer, and the Downloads tab SHALL show "Play" on that entry. At hand-off the source SHALL switch to the library copy without losing position.

#### Scenario: Play after first file
- **WHEN** file 1 of 12 is complete
- **THEN** "Play" is available and starts playback of file 1

#### Scenario: Reaching an unfinished file
- **WHEN** playback reaches the end of the last complete file
- **THEN** the player waits and resumes automatically when the next file completes

#### Scenario: No play before first file
- **WHEN** no file is complete
- **THEN** no "Play" action is shown

#### Scenario: Pause or cancel while playing
- **WHEN** the user cancels the download while listening
- **THEN** playback of completed files continues until they end, then stops with "Download cancelled"

#### Scenario: Seamless library switch
- **WHEN** the download completes during playback
- **THEN** playback continues at the same position from the library copy

### Requirement: Downloads tab content
The Downloads tab SHALL show sections Active (cover, title, progress bar, bytes done of total, time left, pause), Waiting (queued or blocked, with the reason such as "Waiting for Wi-Fi"), Needs attention (with the reason and a fix action), and Finished (with "Added to library"), plus a storage-used footer. Empty sections SHALL be hidden and an empty tab SHALL show an empty state.

#### Scenario: Active entry details
- **WHEN** a book is at 42% of 300 MB with a steady rate
- **THEN** the row shows a progress bar, "126 MB of 300 MB" and "12 min left"

#### Scenario: Time left is not guessed early
- **WHEN** less than 10 seconds of transfer have been measured
- **THEN** the row shows "Calculating" instead of a time

#### Scenario: Finished history
- **WHEN** a book is added to the library
- **THEN** it moves to Finished with "Added to library" and can be removed from the list without deleting the book

#### Scenario: Empty tab
- **WHEN** nothing has been downloaded
- **THEN** the empty state explains how to find books in Search

#### Scenario: Progress updates are throttled
- **WHEN** bytes arrive continuously
- **THEN** the visible progress updates at most twice per second

### Requirement: Needs attention fixes
Each failure SHALL map to a plain reason and one fix action: "Sign in" for `auth-required`, "Manage storage" for low space, "Retry" for network and verification failures, and "Remove" for not-entitled. Plugin-supplied text SHALL be plain text truncated to 200 characters and attributed to the plugin.

#### Scenario: Sign in fixes an entry
- **WHEN** the user taps "Sign in" and completes sign-in
- **THEN** the entry resumes automatically from its saved offset

#### Scenario: Plugin message is plain text
- **WHEN** a plugin error message contains markup
- **THEN** it is displayed literally, truncated and attributed to the plugin

#### Scenario: Several failures
- **WHEN** three entries need attention for the same plugin sign-in
- **THEN** one sign-in resumes all three

#### Scenario: Fix actions are accessible
- **WHEN** a screen reader focuses a fix action
- **THEN** it reads the action and the title, for example "Sign in to continue Dracula", with a 44 pt target

### Requirement: Storage summary and deleting downloads
The Downloads tab SHALL show storage used by in-progress downloads and by finished downloaded books, and free space on the device. Deleting an in-progress or failed entry SHALL free its partial data immediately; deleting a finished book's audio SHALL be done through the library, which the summary links to.

#### Scenario: Summary figures
- **WHEN** two partial downloads use 500 MB and downloaded books use 4 GB
- **THEN** the footer shows "500 MB in progress, 4 GB downloaded, 12 GB free"

#### Scenario: Delete frees space
- **WHEN** the user deletes a partial entry of 500 MB
- **THEN** the in-progress figure drops by 500 MB

#### Scenario: Finished audio is managed in the library
- **WHEN** the user taps "Manage downloaded books"
- **THEN** the library storage view opens

#### Scenario: Summary is readable
- **WHEN** a screen reader reads the footer
- **THEN** it reads one sentence with units spelled out

### Requirement: Downloads accessibility and layout
Every Downloads row SHALL read as one sentence with title, state, percent and time left, SHALL announce state changes (finished, needs attention) politely and progress only at 25% steps, and SHALL support 200% text scale with at least 44 pt targets.

#### Scenario: Row sentence
- **WHEN** a screen reader focuses an active row
- **THEN** it reads "Dracula, downloading, 42 percent, 12 minutes left"

#### Scenario: Progress is not noisy
- **WHEN** progress passes from 24% to 26%
- **THEN** exactly one announcement "Dracula, 25 percent" is made

#### Scenario: Large text
- **WHEN** the text scale is 200%
- **THEN** rows wrap without clipping and the pause control stays reachable

#### Scenario: Progress not colour only
- **WHEN** an entry needs attention
- **THEN** it is marked with an icon and text, not colour alone
