# Downloads

How a book gets from a plugin's "Download" button to the library, what can go wrong on the way, and what has and has not been shown on a real device. It is written for a developer who is new to the project. The binding decisions are in `openspec/changes/add-search-and-downloads/design.md` (D8 to D16); this page explains how the code carries them out and does not replace them. The owner's step-by-step device checks are in [downloads-device-checklist.md](downloads-device-checklist.md); this page does not repeat them.

Code map:

| Part | Where |
| --- | --- |
| Queue, state machine, policies, verification, hand-off (pure Dart) | `packages/golpo_core/lib/src/downloads/` |
| From a finished purchase or a free title to a queued download | `packages/golpo_core/lib/acquisition/download_start.dart` |
| Downloads tab, notification text and routing, engine choice | `app/lib/features/downloads/` |
| Native engines and the two progress surfaces (Dart side) | `app/lib/platform/downloads/` |
| Android engine, work and notification (Kotlin) | `app/android/` |
| iOS engine and Live Activity (Swift) | `app/ios/Runner/Downloads/`, `app/ios/GolpoDownloadsActivity/` |
| The iOS engine in detail | [ios-transfer-engine.md](ios-transfer-engine.md) |
| Debrid providers (Premiumize, TorBox) | [librivox-debrid-device-checklist.md](librivox-debrid-device-checklist.md) and the plugin's own docs |

## The path of a download

1. **The tap.** On a plugin's book screen the user taps Download (or the title was just acquired and the download follows by itself). Paid titles first go through the acquisition flow, which owns the cost and never spends twice for one confirmation; the download step never calls `acquire`.
2. **Asking for the files.** The download step (`AcquisitionEnqueuer`) calls the plugin's `getDownload`. The answer is a *descriptor*: the files with their links, sizes, optional SHA-256 hashes, headers, an expiry, and an optional content key. The descriptor is checked against hard limits before anything is stored: at most 500 files, 4 GiB per file, 20 GiB per title. A descriptor that fails the checks is rejected and stores nothing (no entry, no key).
3. **The queue.** The `DownloadManager` stores one *entry* per title and one row per file in the database, assigns the book id the library will use later, and keeps order first in, first out. Links, header values and keys are not in the database: they live in memory and in secure storage. A second tap on the same title joins the entry that is already there.
4. **The scheduler.** Up to two titles run at once, one file at a time per title. Before a file starts, the network rule and the storage rule run; either may park the entry as *waiting*.
5. **The engine.** The manager hands one file to a `TransferEngine` with an offset, the link, the headers and the host allowlist. The engine writes into `downloads/<entry>/<n>.part` and reports progress. The length of the part file on disk is the truth about how far a file got; the offset in the database is only a hint.
6. **Checking.** When all bytes are there: the length is checked, then SHA-256 is computed in an isolate over the part file (so it works after a resume), then, for an encrypted book, the file is decrypted in an isolate (counter modes stream; GCM writes a temporary file and checks the tag before the rename). The plain file is moved into a staging folder.
7. **Hand-off.** When every file is complete, a handler chosen by the entry's kind takes over. For an audiobook, `ImportService.addCompletedDownload` adds the book to the library with the book id chosen at step 3, and playback that is running goes on from the library copy. A listening position is stored only from then on: if you stop listening before the download is finished, the book starts at 0:00 again. Only after that does the entry become *finished*. The entry id is the idempotency key: if the app dies between the two, the hand-off runs again and does nothing the second time. A companion text (kind `text`) goes the same way into the book it belongs to, and is quiet: Downloads tab only, no progress notification, no Live Activity, no finished notification.
8. **While it downloads.** `DownloadBookSource` lets the player play the files that are already complete from the staging folder, and at hand-off the library moves them and the player switches to the library copy by book id. If the player has not moved over within 10 seconds, it is paused rather than left reading deleted files.

## States

An entry is in one of these states (`DownloadEntryState`):

| State | Meaning |
| --- | --- |
| `preparing` | The plugin is still getting the files ready (a debrid provider); no files yet, nothing to schedule. See "Debrid providers". |
| `queued` | Has files, waiting for one of the two slots. |
| `waiting` | Held back by a rule; the stored reason is `waiting-wifi`, `waiting-network` or `low-storage`. Leaves by itself when the situation changes. |
| `active` | Transferring, or checking or decrypting a file. |
| `paused` | The user paused it. The part files stay. |
| `needsAttention` | Stopped until the user acts. A stored reason and a fix say why: sign in, plugin settings, manage storage, try again, remove. |
| `finished` | Handed off. |

A file is `pending`, `transferring`, `downloaded` (all bytes there, not yet checked), `verifying`, `decrypting`, `complete` or `failed`. The pure state machine is `download_state_machine.dart`; the manager owns every move.

## The two engines

The same manager drives either engine through the `TransferEngine` interface.

- **The Dart engine** (`HttpRangeEngine`) runs inside the app, one file at a time, with ranged requests (`Range` plus `If-Range`), up to 5 retries per file with waits of 2, 4, 8, 16 and 32 seconds (the count starts again after an attempt that wrote bytes), and a longer wait for `Retry-After` up to 5 minutes. It only works while the app process runs. Every host test and test against the fake range server uses it, and it is the fallback everywhere the native engine is off.
- **The native engine** moves the bytes while the app is in the background. One rule decides (`useNativeTransferEngine`, one build flag `GOLPO_NATIVE_TRANSFER`):
  - **Android: on by default.** A build with `--dart-define=GOLPO_NATIVE_TRANSFER=0` (or `false`) turns it off. It is WorkManager work with a `dataSync` foreground service.
  - **iOS: off by default.** Only a build with `=1` (or `true`) uses the background `URLSession` engine; every other iOS build uses the Dart engine in the foreground. It has not run on an iPhone yet, which is why it is off. See [ios-transfer-engine.md](ios-transfer-engine.md) for its design and its own twelve-step check.

On iOS the system moves the bytes even when the app is suspended or not running, but checking, decrypting and hand-off are Dart's and wait until the app is given time (a short background task of about 25 seconds after a file, otherwise the next launch). A finished download may show "Finishing" for a while for that reason.

## How Android goes on without the app

This is the part that is easy to get wrong. The full account, with the reasons, is in design D13 ("One work per entry on Android"); in short:

- **One work per title.** One WorkManager work runs all the files of an active title in order, and holds one foreground service from the first file to the last. (One work per file lost its service with each file, and Android refuses to start a new foreground service from the background.) Its input is the entry id only.
- **Stored requests.** The manager starts the first unfinished file, then gives the engine the files behind it as stored requests. A request is saved, and a worker marks it done, under one lock, so no file falls between the two. Rows in the database change only when the manager reaches a file. Without the app, nothing in the database changes; the next launch reads what the engine reports and adopts a finished file only when its part file is whole.
- **Requests are deleted** whenever something takes the title out of `active`: pause, cancel, plugin removal, needs attention, a refreshed link. The engine stops the title as a whole and deletes all its requests, so no old link is ever tried again. At launch it does the same for anything left over.
- **A swipe from Recents.** The process may live on for a while, and the service goes on. If the process is killed, the service dies with it.
- **A killed process.** WorkManager runs the work again later, usually without a foreground service (Android refuses one from the background), in stretches of about ten minutes. The new run continues from the part file with the stored requests, so no file is fetched twice.
- **Retries.** A network failure while the app is not listening does not end the title: the work ends with `Result.retry()`, the requests stay, and WorkManager runs it again with the network constraint and a wait that grows by 10 seconds each time. The limit is 10 runs in a row without a new byte and 50 in all (each with the transfer's own 5 retries), counted on disk across processes; then the title ends as after any other failure, and the next launch asks for a fresh descriptor. An HTTP answer, 5xx too, is not a network failure and ends the run.
- **A refused link.** Without the app, a refused link ends the run and deletes the requests; with the app, the manager refreshes the descriptor once (no attempt counted).
- **Pauses to expect.** After a kill, Android may keep the work waiting. The timer is batched by the system, so a 20-second wait can become two and a half minutes, and Android can cut the network of an app that is in the background with neither a job nor a service. Expect the percent to stand still for up to a couple of minutes after a kill, then go on. A queued third title waits for the app: only the two active titles go on without it.
- **The foreground service is not guaranteed.** The worker counts the service only when the system lists it, looks again at every file and about once a second while bytes move, and after a refusal asks again at most once a minute. Android 15 and later limit a `dataSync` service to about six hours a day; when the limit is used up the work goes on as plain background work and the notification says "Continues when Android allows". Opening the app clears this.
- **A small journal** (`TransferJournal`, in the app's no-backup folder) remembers which files finished and the validators of broken-off partial files, so a new process can resume. It never holds a link, header or key.

## Network, storage and expired links

**Network (`NetworkPolicy`).** The platform reports `wifi`, `ethernet`, `cellular`, `metered` (Wi-Fi the system marks as metered, treated as cellular) or `offline`. Offline: the entry waits ("Waiting for network"). Metered or cellular with "Download over Wi-Fi only" on (the default): it waits ("Waiting for Wi-Fi"). A plugin may override the global setting, and "Download now on cellular" allows one title once. Any change of network or setting runs the scheduler again. On Android the network rule is also the work's constraint, and a changed setting replaces the work.

**Storage (`StoragePolicy`).** The bytes still needed plus 10% must fit in the free space, else the entry waits with "Not enough storage" and shows what it needs and what is free, with a Manage storage action. On Android the native side applies the same rule before each file.

**Expired and refused links (`DescriptorRefresher`).** A descriptor lives in memory only. When it expires or is within 60 seconds of expiring before a file starts, and after a 401, 403 or 410, the manager asks the plugin again. The new descriptor must be the same as the first in everything except links, headers and expiry: the same file count and order, sizes, hashes, MIME types and key. Otherwise the entry stops in `needsAttention`. At most 3 refreshes per title per run. If a refreshed link moves a partly downloaded file to a different registrable domain, that file starts again from byte 0, so one part file is never built from two servers' copies. An `auth-required` answer becomes the "Sign in" fix, and after sign-in the entries of that plugin resume by themselves.

**Pause and cancel.** Pause keeps the part files. Cancel always asks first inside the app ("Cancel <title>?") and then deletes the part data. A start-up sweep removes folders that no entry owns, and never follows a symbolic link.

## Notifications and the iOS Live Activity

There are three types, each with its own switch in Settings, Notifications: **Download progress**, **Download finished** and **Needs attention**. Android has a channel for each.

- **Progress, Android.** One ongoing notification for the whole queue, owned by the foreground service: the current title, a bar, a line such as "42% · 210 MB of 500 MB · 12 min left · 2 queued", and the actions Pause and Cancel. It is updated at most twice a second. With the progress switch off, the service still needs a notification, so the minimal one shows: "Golpo", "Downloading in the background", no bar, no buttons.
- **Pause and Cancel from the notification.** Pause stops every active title natively and shows a separate "Paused" notification with Resume and Cancel. It works with the app gone: the stop and the "paused" fact are kept in the app's preferences, because the process may end right after. Resume with no app running opens the app instead. Cancel never cancels from the notification: it opens the app on the Downloads tab with the confirmation. A button only works with the notification of this install.
- **A dead process leaves no notification.** Posted with no foreground service behind it, a progress notification times out 90 seconds after its last update.
- **Finished and needs attention.** Local notifications. Finished ones are grouped, with a Play action; attention ones are coalesced per plugin and carry the fix ("Sign in to continue <title>"). Text entries post none. A preparing title is neither counted nor named in any notification.
- **iOS Live Activity.** One activity for the whole queue, driven from Dart through the channel `golpo/live_activity` (`start`, `update`, `end`, and `takeCommands` for the buttons). It updates in 1% steps while the app runs, but only at file boundaries while the app is suspended, so it can show a stale bar; it is a convenience, never the truth. The system ends an activity after about 8 hours; the app renews it in front after 7 hours 45 minutes. If the user swipes it away, no new one appears while that queue goes on. A tap on the activity (or the island) opens the Downloads tab through the command `openDownloads`; the tap address it carries is kept from Flutter by the scene delegate, and the router sends it to Downloads should it arrive anyway. The device checklist still asks the owner to confirm this on an iPhone. The Dynamic Island, its buttons (iOS 17 and later) and the finished "Ready to play" state are all in `app/ios/GolpoDownloadsActivity/`. Permission is requested once, at the first download, and never blocks it.
- **Permission refused.** Downloads go on. The Downloads tab shows the line "Notifications are off." with a link that opens the app's page in the system settings.

**What may appear outside the app** (the lock screen, a notification, the island, a screen reader's reading of them): a title, counts, sizes, a percent, a time left, and Golpo's own fixed words. Never an account name, an address or host, a provider key, a token, a file path, a plugin or item id, a message from a plugin or a server, or a price or credit. One function, `OutsideAppText.line` in `app/lib/features/downloads/outside_app_text.dart`, makes every line plain at the point where it leaves the app (control characters and bidi marks go, every word that holds a link, address, e-mail, path or `name=value` pair is dropped, the rest is cut). The native sides filter a title once more with the same patterns. Words that are Golpo's own are built from codes, never from a plugin's text. The notification privacy test is what catches a new surface that skips it.

## Debrid providers

Some sources (Premiumize, TorBox) turn a torrent into files on their own servers first. While that happens `getDownload` answers that the files are not ready, with an optional detail, and the download step asks again by itself: no earlier than 10 seconds and no later than 120 seconds apart, on any network (the file transfer that follows still obeys the Wi-Fi rule), and not at all while the device is offline. It gives up after 30 minutes from the first answer and the entry needs attention with "This is taking longer than usual" and the fixes Try again, Plugin settings and Remove. Polling runs only while the app runs; if the process is gone the provider keeps preparing and the app resumes polling when opened.

The entry is stored as `preparing` and shown in the Active section with the status "Preparing download", one fixed detail line, the time waited, a bar (determinate when the percent is known) and Cancel. The detail line is one of a fixed set of sentences filled only from the validated detail:

- "Sent to {provider}. Preparing: {n}%" while the provider is fetching and gives a percent (never above 99);
- "Sent to {provider}. Waiting in its queue." when it has not started;
- "Sent to {provider}. Stopped at {n}%: nobody is sharing the rest of the files right now." when the provider has a part and nobody shares the rest (stage `queued` with a figure above 0);
- "Sent to {provider}. Almost ready." once the fetch is over and the provider is copying or finishing the files: once any figure above 0 has been seen for a transfer, every later answer without a figure reads this, so the row never goes back to "Waiting" for the last minute;
- "Sent to {provider}. Waiting for it to prepare the files." for any other case;
- "{plugin name} is preparing this download." when no provider is known; "Offline. Golpo will check again when you are back online." while offline.

When the percent has been the same for 5 minutes (`DownloadLimits.downloadPrepareStandstill`), whatever the stage, the row and the book screen add "Nothing has changed for a while. You can keep waiting, cancel, or change where {plugin name} downloads from in its settings." and a "Plugin settings" button beside Cancel. Only the listener changes the route. The next check reads the new setting, so the same row then downloads from there. The checks go on as before, because a stopped fetch can continue, and the 30 minutes end the wait as for any other preparing download. The time of the last change is kept with the entry, so a restart does not start the 5 minutes again.

When the descriptor is accepted, the same entry (same id and book id) becomes `queued` with its files, so the title never shows twice. Nothing a plugin writes reaches a notification.

## Security rules every hop follows

Every request of a download, on every engine, follows these rules (design D12; the iOS table is in [ios-transfer-engine.md](ios-transfer-engine.md)):

- HTTPS only, the default port, no user info, no IP-address links.
- The host must match the plugin's allowlist, on the first request and on every redirect (at most 5 redirects). The entry `*` (plugin API 1.3) matches every public host name: never an IP address, a single-label name, a local or special-use name, or a name under `.test`. All other rules here apply to it unchanged, and a development host is reached only by an entry that names it.
- No address in a private or special range: loopback, private, link-local, carrier-grade NAT, multicast, reserved, IPv4-mapped, and the like. The Dart and Android engines pin the connection to the vetted address (Android with its own DNS); iOS cannot, so it checks before the task and on each redirect and audits the connected address afterwards. A DNS-rebinding window remains on iOS and is accepted in the design.
- Headers from the descriptor go only to the file's own host, never to a redirect target, and are kept in secure storage, not the database. Keys are read from secure storage and deleted at completion or cancel.
- A size limit: the transfer stops when more bytes arrive than the descriptor said; hash and length are checked before anything reaches the library.
- No cache, no cookies, default TLS trust only.
- Part files only at the engine's own path, with canonical-path checks and no symbolic links.
- Failures state a specific reason by code, never a link, header or key. A secret-leak test runs real plugin code that puts a token in its links and errors, and checks that no log, error text, Downloads row or backup shows it.

## Limits, and what has been shown where

Limits of the design that a developer should keep in mind:

- At most two titles transfer at once, and without the app on Android only those two go on.
- iOS cannot decrypt, verify or hand off while the app is suspended; Live Activity bars are only as fresh as the last file boundary.
- Android 15 and later give a `dataSync` service about six hours a day.
- A killed Android process means waits of up to a few minutes before WorkManager runs the work again.
- The iOS native engine is off by default.

**Shown on a real tablet** (Samsung Galaxy Tab S8, Android 16, 2026-12-26):

- A 68-file book finished after the process was killed at file 9. No file was fetched twice. The wait before it went on was up to about two and a half minutes.
- Pause from the notification works with the process gone, and the download later resumed from the part file.
- A 17-file book through Premiumize finished after the process was killed before its first file was done.

**Shown only in tests** (fake range server, fake channels, Swift rules run on the Mac): the network and storage policies, link refresh, hand-off and its repeat, the notification text and its privacy rule, the Live Activity and island logic, the security rules of both engines, the preparing lines, and all of the iOS side.

**Not shown on any device yet:** a change of Wi-Fi during a download, low storage, TorBox in the background, Android's real foreground time limit, and anything at all on an iPhone (the iOS engine, the Live Activity and the island).

The scenarios that only a device can show are tagged `@owner-run` in `features/downloads/` and each is named in [downloads-device-checklist.md](downloads-device-checklist.md); a guardrail test fails when one is missing there.
