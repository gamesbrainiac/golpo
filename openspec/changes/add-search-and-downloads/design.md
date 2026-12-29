# Design

## Context

See proposal.md (Why). This change sits on four others: `bootstrap-foundation` (BDD harness, shell with Search and Downloads tabs, design tokens), `add-library` (repository, storage root, `ImportService.addCompletedDownload(descriptor)` taking source id, source URL and optional metadata), `add-playback` (`BookSource`, a per-file completeness stream; the engine waits at the end of the last complete file) and `add-plugin-runtime` (`PluginGateway` with `search`, `getDetails`, `getAccount`, `signIn`, `getDownload`, `acquire`; `DownloadDescriptor` and `ContentKey` types; the library-private `SpendConfirmation` and confirmation controller; error taxonomy and rate-limit back-off; account orchestration; secure storage; the secure HTTP client policy). Requirements live in `specs/unified-search`, `specs/book-acquisition` and `specs/downloads`; this document explains how.

Hard constraints from the project context: plugins return descriptors and never touch files; the host downloads, verifies, decrypts and hands off; spending is host-mediated; no DRM circumvention; podman only for containers; tests use fake plugins, not `add-reference-plugins`.

Code placement:

| Area | Location |
| --- | --- |
| Search coordinator, source adapters, query normaliser, badge mapping, duplicate matcher, recent searches | `packages/golpo_core/lib/src/search/` |
| Acquisition controller (state machine), cost authority, audit store, pending-entitlement poller | `packages/golpo_core/lib/src/acquisition/` |
| Download manager, queue, per-file state machine, verifier, decryptor, policies, `DownloadStore`, `TransferEngine` interface, `DownloadBookSource` | `packages/golpo_core/lib/src/downloads/` |
| Drift tables `recent_searches`, `acquisition_attempts`, `downloads`, `download_files` and their migration | `packages/golpo_core/lib/library/db/migrations/` (registered with the library list) |
| Gateway cancellation and descriptor-refresh adapters | `packages/golpo_plugin_host/lib/src/gateway/` |
| Search tab, sources sheet, book detail, sample preview player | `app/lib/features/search/`, `app/lib/features/book_detail/` |
| Downloads tab, notifications glue | `app/lib/features/downloads/` |
| Native transfer engines (iOS URLSession background, Android WorkManager and foreground service), connectivity and free-space probes | `app/lib/platform/downloads/`, `app/ios/`, `app/android/` |
| Gherkin | `features/unified-search/`, `features/book-acquisition/`, `features/downloads/` |
| Fake plugins and a fake range server | `packages/golpo_core/test/fixtures/fake_plugins/`, `tools/fake-range-server/` |

## Goals / Non-Goals

**Goals:**
- All policy (queue order, retry, verification, network rules, cost authority, confirmation) is pure Dart in `golpo_core`, tested with fakes and a fake clock; platform code only moves bytes and reports facts.
- A failing, slow or hostile source can only affect its own section, its own download, its own spend attempt.
- No byte-level state lives only in memory: restart and process death lose at most the bytes since the last flush.

**Non-Goals:**
- No change to plugin contracts; gaps found are listed in Open Questions.
- No per-chapter download, no streaming playback of un-downloaded books, no cloud sync of the queue.

## Decisions

### D1. Search is a coordinator over `SearchSource` adapters
`SearchCoordinator` (`golpo_core/lib/src/search/`) exposes a `Stream<SearchState>` for a query. Each `SearchSource` (`LibrarySearchSource` wrapping the library search from `add-library`, `PluginSearchSource` wrapping `PluginGateway.search`, and a text section per `texts`-capability plugin whose real `TextSearchSource` comes from `add-companion-texts`) is run concurrently and yields its own `SourceState` (loading, results, empty, error, authRequired, rateLimited, offline, timedOut). The coordinator merges them into one immutable state with fixed section order (library, then plugin order from plugin management), so late arrivals never reorder. Alternative: one future per source in the UI layer, rejected because cancellation, ordering and tests would be duplicated in widgets.

### D2. Waits, generations, cancellation and remembered answers
The UI feeds text into a `QueryController` that normalises (trim, collapse, 200 character cap, 2 character floor), waits on an injected `Clock`, and stamps each issued query with a monotonically increasing generation. Results carry their generation and are discarded when stale; additionally each source call receives a `CancelToken` that the gateway maps to the sandbox's cancellation so the plugin's pending host operations abort. Pagination tokens are stored per generation and source, so a token can never cross queries. Per-source deadline is 15 s (the gateway's own deadline remains the hard limit). Alternative: rely on discarding only, rejected because a runaway plugin would keep burning its call budget.

Plugins call web services, so they are asked less often than the library (owner, 2026-12-28). One query has two moments under one generation: the library is searched 300 ms after the last keystroke (`QueryIssued` with `asksPlugins` false, the sections of the plugins are `idle`), and the plugins are asked 2 s after it (`PluginsAsked`), or at once on submit. Below 3 letters only submit asks them. Because the generation stays, the library's section is not touched and nothing is announced twice. Submitting the query that is already shown asks only the sources that have no answer to show, and reads the candidates again. Alternative: ask only on Search, not chosen by the owner.

`SearchMemory` keeps the finished answers of plugins for 10 minutes, keyed by query, section id and plugin version, at most 40 sections and 2,000 rows, least recently used first out. A stamp per plugin, taken when a call starts, rises when the plugin, its account or its settings change, so an answer from before the change is not kept. It is shared by the Search tab and the Link a text screen and is never written anywhere. What can go out of date sooner: the library hints, which are worked out again each time; and the availability badge, which stays at most 10 minutes, is dropped when the account changes (spending a credit changes the balance), and never decides an action, because the detail screen reads the details again (D5). Download links are not part of search results. While the device is offline nothing is shown from memory, so that "Showing your library only" stays true. A page token of a remembered section may have expired at the store; no error code says so, therefore "Try again" after a refused page starts at the first page. Alternative: keep the answers in the database, rejected because they are worthless after minutes and would put queries on disk.

### D3. Search results are a view model, not plugin objects
`SearchResultVm` is built from validated items only (`add-plugin-runtime` already drops invalid items): text truncated to display limits, at most 50 items per page, de-duplicated by id, availability mapped to a `Badge` enum with a spoken label. Covers load through a host image loader limited to the plugin's allowlisted HTTPS hosts, no cookies, 2 MB cap, placeholder otherwise. The duplicate matcher runs against a library index: exact on recorded (source id, item id) and fuzzy on diacritic-folded title plus first author (reusing the library's normaliser). Fuzzy matches only hint.

### D4. Recent searches and source preferences
Stored in Drift (`recent_searches`: query, last_used) with a cap of 10 and in the settings store (include-in-search per plugin, history on/off). Excluded from the library backup. Offline detection comes from the platform connectivity probe behind an interface; offline queries skip plugin sources entirely and the coordinator re-issues them on reconnect.

### D5. Acquisition is a state machine that owns the cost
`AcquisitionController` (`golpo_core/lib/src/acquisition/`) states: loadingDetails, ready, confirming, acquiring, pending, verifying, enqueuing, done, and error variants. It derives the action set from `getDetails` plus `getAccount` plus the library index, never from the search badge. It rejects non-positive or non-integer credit costs, any price, and unknown or non-credit methods (`credit` is the only valid method). Before confirming it re-fetches details if older than 60 s and compares cost to what was displayed.

### D6. Confirmation reuses the runtime's `SpendConfirmation`, never skipped
This change does not create a second confirmation type. The sheet, the single-use token and the "no other constructor" guard are `add-plugin-runtime` tasks 4.6 and 4.12; the detail screen calls that controller. The detail screen only adds the host-rendered credit button that opens that sheet. Every credit spend shows the sheet; there is no setting, in the app or a plugin, and no inline or one-tap mode that skips it. Money purchases are not supported, so there is no price display or money action. The audit store records the confirmation as always a sheet. Alternative: skip confirmation behind a setting, rejected by product decision.

A confirmation is also bound to the plugin's generation: a number per plugin in `PluginScheduler`, raised by update, install, removal, off and on, sign-in and sign-out (when the call starts and when it ends), a finished sign-in sheet, and an account read that names another account. The controller notes the number before it reads details and account, the approval and the confirmation carry it, and the scheduler compares it in the step that hands `acquire` to the runtime, so a queued spend is covered too. The host knows an account only by the `displayName` the plugin gives: the same name after an ended session counts as the same account, no name counts as another one. While the plugin has the `acquire`, it cannot open a sign-in sheet (owner decision of 2026-12-28, D7 of add-plugin-runtime), so the account cannot change under a running spend either: the purchase ends as signed out, and the sign-in leads to a new confirmation.

### D7. Uncertain outcomes are first-class
After a confirmed `acquire` any failure other than a clean rejection (`not-entitled`, `auth-required`, `rate-limited`) is recorded as `unknown` (also when the host stopped the call after the plugin had it: `GatewayError.delivered`, set by the scheduler for a removal, a turning-off and a pause), followed by an account refresh and an entitlement probe via `getDownload`. The controller never calls `acquire` twice for one confirmation, and `pending` is polled with `getDownload` (2 s doubling to 30 s, 2 minute cap), never by re-acquiring. The audit store (`acquisition_attempts`) keeps no token or credential and outlives plugin removal.

### D8. Download state machine in core, bytes in a `TransferEngine`
`DownloadManager` owns the queue and persists entries (`downloads`) and files (`download_files`: index, state, size, expected sha256, part length, validators, attempts). File states: pending, transferring, downloaded, verifying, decrypting, complete, failed. Entry states: queued, waiting (reason), active, paused, needsAttention (reason, fix), finished. Each entry has a `kind` (`audiobook` or `text`) and a `bookId` assigned at enqueue. A scheduler picks entries FIFO up to 2 active, one file at a time per entry. The `TransferEngine` interface (`start(file, offset, url, headers, allowlist)`, progress stream, `pause`, `cancel`) has three implementations: a Dart `HttpClient` engine (used by tests against `tools/fake-range-server/` and as the foreground fallback), `IosBackgroundEngine` and `AndroidWorkEngine`. Alternative: depend on a third-party downloader package for everything, rejected because allowlist and redirect enforcement, validators and decrypt integration need to be ours.

### D9. Resume, verification and decryption pipeline
Per file: transfer into `downloads/<entryId>/<n>.part`; on resume send `Range: bytes=<len>-` with `If-Range`; part length on disk is the truth, the database offset is advisory. On completion: length check, then SHA-256 in an isolate over the part file (re-read, so it works after resume), then decrypt in an isolate: CTR schemes stream with counter offset, GCM buffers to a temporary output and verifies the tag before the rename. Plain output is moved atomically into the staging directory used for hand-off. `sizeBytes` and `sha256` describe the transferred bytes (ciphertext when encrypted). Keys are read from the secure storage entry the gateway wrote at descriptor acceptance (runtime task 4.5) and deleted at completion or cancel.

### D10. Descriptor refresh
`DescriptorRefresher` calls `getDownload` when `expiresAt` is within 60 s, before every resume, and after 401, 403, 410. The refreshed descriptor must be structurally equal in file count, order, sizes and hashes, else the entry stops in needsAttention. Maximum 3 refreshes per run. `auth-required` maps to the "Sign in" fix; after sign-in the plugin account orchestration emits an event that resumes all entries of that plugin.

### D11. Network and storage policy as pure functions
`NetworkPolicy.decide(entry, networkKind, settings)` returns allow or a waiting reason; `StoragePolicy.check(remainingBytes, freeBytes)` requires remaining plus 10%. The platform supplies `NetworkKind` (wifi, ethernet, cellular, metered Wi-Fi treated as cellular, offline) and free bytes through interfaces in `app/lib/platform/downloads/`. A change event re-runs the scheduler.

### D12. Transfer security
The Dart engine uses the plugin host's secure HTTP client policy (allowlist, HTTPS only, redirect re-check, private-address block). Native engines get the allowlist and enforce it in the redirect delegate; Android also resolves through a custom DNS that rejects private ranges. iOS background URLSession cannot intercept name resolution, so the iOS engine pre-resolves and checks the first-hop host before starting each file and re-checks on every redirect; a residual rebinding window is accepted and documented in Risks. Descriptor headers go only to the file's own host and are kept in secure storage, not the database.

### D13. Background and notifications
Android: WorkManager with a foreground service (type `dataSync`) shows a progress notification, channels as defined in D16; Android 13 notification permission requested at first download, never blocking. iOS (minimum 16.1): background `URLSession` with a delegate relaunch handler; finalisation (verify, decrypt, hand-off) runs when the app is next given time, using a short background task when available, otherwise at next launch. Completion and attention notifications are local notifications with title only; text entries post none. Both platforms reconcile native task state with the database at startup (`DownloadReconciler`).

**One work per entry on Android (task 3.46).** A work per file loses its foreground service with the file, and Android refuses to start a new one from the background; and a manager that hands over one file at a time leaves nothing to do once its process is gone. So:
- One WorkManager work per active entry runs the entry's stored requests in ordinal order (`EntryQueue`), one at a time, and holds one foreground service from the first to the last. A request is saved, and a worker decides that it is done, under one lock (`EntryGate`), so no file is left behind between the two. Work input is the entry id only.
- `DownloadManager` starts the first unfinished file as before, then gives an engine that is a `QueueAheadEngine` (optional; Android only) the pending files behind it. Rows change only when the manager reaches a file: it calls `start` as always, and the engine reports what has happened to that file since instead of fetching it. The Dart and iOS engines run file by file, as before. What cannot be handed over (the descriptor lacks it, a refused link) ends the list, and the manager meets it in its turn.
- Whatever takes an entry out of `active` (pause, hold, cancel, plugin removal, needs attention), and every descriptor refresh, first stops the entry natively as a whole: worker stopped, all its requests deleted. At launch the engine does the same for everything left, then reports the finished files; the reconciler adopts a `pending` or `transferring` file only when the report and the whole part file are there.
- A failure of any kind but the one below ends the entry's run natively and deletes the requests behind it: no file is skipped, no old link is tried again. With the app there, Dart hears of it when it reaches the file (a refused link goes through D10, one refresh, no attempt counted). Without the app nothing more runs for that entry and the notification goes; the next launch asks for a fresh descriptor and goes on from the part file.
- A network failure while no Dart side listens does not end the entry: its requests stay stored and the work ends with `Result.retry()`, so WorkManager runs it as a new job, with the network constraint and a wait that grows by 10 s each time, and it goes on from the part file. Limit: 10 runs in a row without a new byte, 50 runs in all (each with the transfer's own 5 retries), counted on disk across processes; then the entry ends as after any failure. Pause, cancel, plugin removal and the next launch delete the kept requests and the count. HTTP answers, 5xx too, are not network failures. Reason: a process Android restarts after a kill can run the worker with neither a job nor a service, and Android then cuts its network after about a minute.
- Seen on the tablet (2026-12-26, Android 16): after a kill, WorkManager's job was cancelled 83 ms after its start and the worker ran on in the process without it. Android then blocked the network of the app's uid (`onBlockedStatusChanged callback true`), as it was in the background with neither a job nor a service. The next attempt ran as a proper job and had the network throughout. Its 20 s wait became 2 min 26 s, because Android batches the timer.
- A foreground service counts only when the system lists it as one (`ForegroundHold`): `setForeground` also returns when Android refuses the service afterwards. The worker looks again at every file and about once a second while bytes move; the notification's timeout, the wait for the app and the log follow that. After a refusal it asks again at most once a minute without the app.
- Stop reason "foreground time limit" sets the flag only when this worker itself had asked for the service. After a kill Android may start WorkManager's old service again by itself and refuse it at once (`FGS (dataSync) timed out`, "Time limit already exhausted"), before any worker runs; that says nothing about the new worker.
- `TransferJournal` (plain, `noBackupFilesDir`) remembers per file that it finished, or the validators of its partial bytes with a hash of their host, so a broken off file resumes in a new process. Never a link, header or key.
- Before each file the native side applies the storage rule of D11 to the bytes the entry still needs. The network rule is the work's constraint; a changed setting replaces the work.
- Without the app the notification shows the whole entry's percent (sizes sent with each request). Posted with no foreground service behind it, it times out by itself 90 s after its last update, so a dead process leaves none. A Pause tapped without the app stops every entry and is kept in the preferences, as the process may end right after.
- While the app is there, a worker with nothing left holds its service up to 30 s, or until the app clears the notification, so a refreshed link or the next title does not need a new service from the background.

Limits: when the process itself is killed the service dies with it. WorkManager runs the work again later, usually without a foreground service (Android refuses it from the background), in stretches of about ten minutes, with the waits above after a network failure. Only active entries (two) go on without the app; a queued one waits for it. Alternative: one worker for the whole queue, rejected because WorkManager's network constraint is per work and "Download now on cellular" is per entry.

### D14. Hand-off and play-while-downloading
Hand-off goes through a registry keyed by entry `kind`. The `audiobook` handler calls `ImportService.addCompletedDownload` once all files are complete, passing the `bookId` assigned at enqueue (so running playback can move to the library copy; a position is stored only from then on, owner decision of 2026-12-22), ordered staged file paths, chapters, metadata, source id (plugin id) and source URL (`golpo://plugin/<pluginId>/book/<itemId>`), then marks the entry finished only on success; an idempotency key (entry id) makes a repeat after a crash a no-op. `add-companion-texts` registers the `text` handler; text entries are quiet: Downloads tab only, no progress notification, Live Activity, finished notification or Play action. Before hand-off, `DownloadBookSource` (implements `BookSource` from `add-playback`) exposes the staged complete files and a completeness stream, so the player can play from the staging directory; at hand-off the library moves the files and the source is swapped by book id. Alternative: register a partial book in the library at the first file, rejected because `addCompletedDownload` is defined for completed books and half-registered books complicate duplicates, backup and deletion.

### D15. UI structure
Search tab, book detail and Downloads tab are Riverpod providers over the core controllers, with widgets in the three `app/lib/features/` folders. Progress is throttled to 2 updates per second at the provider layer, accessibility announcements at 25% steps via a semantics live region. Empty, loading and error states reuse the foundation's empty-state widget.

### D16. Notification surfaces
Alerts use `flutter_local_notifications` (or an equivalent plugin behind a `DownloadNotifier` interface in `app/lib/features/downloads/`) with four Android channels across the two changes: "Download progress" (low), "Download finished", "Needs attention" and the sleep timer's own. The Android progress notification is owned by the foreground service in `app/android/` with type `dataSync` (Android 14 requires the declared type and permission `FOREGROUND_SERVICE_DATA_SYNC`); a single summary notification is updated from the queue state, throttled to 2 updates per second. Finished notifications are grouped under one summary; attention notifications are coalesced per plugin. The iOS Live Activity is a small ActivityKit widget extension in `app/ios/GolpoDownloadsActivity/` (SwiftUI, `ActivityAttributes` with title, progress and queued count), driven from Dart through a platform channel `golpo/live_activity` in `app/lib/platform/downloads/` with `start`, `update` and `end`. Action taps route through go_router deep links (`/downloads`, `/plugins/<id>/sign-in`, `/player/<bookId>`). Lock-screen text is titles and counts only. Per-type switches live in the settings store; the iOS permission is requested at first download. Alternatives: a third-party Live Activity plugin, rejected because it adds a dependency with a widget-extension template we cannot audit; local notifications as a progress surface on iOS, rejected because they cannot update live.

### D17. Making room when six runtimes are busy (task 4.7)
At most six plugin runtimes are loaded, and before this rule a busy one kept its place until its call ended (30 s, or 120 s for `getDownload`). Six plugins that hang therefore locked out every other one. The rule, in `PluginScheduler`:
- An idle runtime goes first, as before. When none is idle and the first waiting plugin has waited 3 s (`pluginPlacePatience`), the running call that started longest ago is put out, if it has run at least 3 s. One at a time, so a plugin that waits never costs more than one call. With the 2 s a worker gets to confirm a cancel, a waiting call starts within 5 s. The cap of six, the memory limit and every deadline stay as they are; a place counts as free under the same conditions as before.
- A plugin with more calls queued gives its place up between two of them while others wait, and goes to the end of the line. Otherwise a full queue of hanging calls would hold the place for five turns. Its queued calls are kept.
- Never put out: a call bound to a confirmation (`acquire`), the balance reads the ledger makes around it, a sign-in or sign-out, a call that has opened the sign-in sheet (also after the user answered it), and any call of a plugin that has one of these waiting in its queue. Cutting off a spend costs the listener money or leaves it `unknown`. The scheduler reads this from how the call was made, not from names a plugin controls.
- The call that is put out ends with `rate-limited` reason `slot-needed` and a retry hint of 1 s: a search section says "Try again", a book page says that the plugin is busy, a link refresh counts it as a passing failure. It is no fault (it never counts toward suspension) and starts no back-off. The plugin's own log gets one warning that says why; it does not name the other plugin.

Why an attacker gains little: plugins cannot start calls, so only the app's own calls can wait. The longest running call goes, so plugins that hang go before honest ones that answer. No call is touched in its first 3 s, and being put out leaves no mark on a plugin. Holding a place for good would take six spends, sign-ins or sign-outs that the user started, or sign-in sheets, of which one can be open at a time.

Accepted: with six slow but honest plugins and a seventh, one call that has run for 3 s or more is lost and must be tried again; the other five finish. It is not run again by itself, since seven slow plugins would then take turns without any finishing. A place comes free every 3 s for each group of six, so an honest plugin behind six more waiting ones needs about 6 s. A hanging plugin that is put out is not counted as faulty, so this alone never pauses it. Alternatives: more runtimes, rejected because of memory; a shorter deadline for everyone, rejected because it stops slow plugins with nobody waiting; choosing by past faults, rejected as a second rule that a plugin could learn to avoid.

### D18. The same audiobook twice in one book
A source may deliver every format an item has, and Golpo joins all files of a download into one book. The check (`packages/golpo_core/lib/library/copies/book_copies.dart`) is a pure function over what the library stores: file durations and the chapter list. No audio is decoded and nothing is hashed.

**The rule.** The chapter list is cut into 2 or more equal runs. Every run must start at a file border, no chapter may cross that border, and the runs together must be the whole book. Against the first run, every other run must have the same titles in the same order (case, accents and spaces folded), every chapter length within 2 s, and a total length within 30 s. One file against a folder of files is the same rule, because a run may hold any number of files.

**Why it is safe.**
- The lengths are the proof, not the titles: "Chapter 1" to "Chapter n" is what most books say. Two different recordings may agree on a chapter within 2 s by chance, but every chapter has to agree, and at least 5 of them with clearly different lengths. (This is reasoning, not a measurement over many books.)
- Equal lengths prove nothing when all chapters are alike (files cut every 10 minutes, a course with fixed lessons). So the run must hold at least 5 chapter lengths that lie more than 10 s (five times the tolerance) apart, hence at least 5 chapters.
- The copies seen on a device (2026-12-28: 84,384,031 ms and 84,377,504 ms, 113 chapters each) differed by about 1 s per chapter and 6.5 s in total, so both limits leave room.
- Unknown durations, blank titles, no stored chapters, a file of its own beside the copies (a bonus, a preview) or other titles in the other format: nothing is said. A missed copy costs space; a wrong report could cost a book.

**The question.** `BookCopyKeeper.watchUndecided` reads the candidates with one grouped query, starts with the Library screen after the first frame, and runs again when book files change. That covers downloads, imports and older books with one path. "Keep both" is the settings row `book.<id>.copies` with a fingerprint of the files (sizes, lengths, chapter count), so there is no schema change and new files ask again. The notice is on the row and the detail page; the action stays on the detail page after "Keep both", for a listener who changes their mind.

**Keeping one copy.** Order: the kept files are checked on the device; the player lets the book go, which saves the place; one transaction moves positions, matches and points, removes the parts and chapters of the other copies, renumbers the rest and writes the paths to delete to the settings row `book.<id>.removed`; the player opens the book again; the files are deleted and the row goes. A kill before the commit leaves both copies. A kill after it leaves one, and the leftover sweep at the next start deletes the files in the row (never one a part still names). A time maps chapter by chapter: same chapter, same offset, cut to the kept chapter's length.

**Matches.** The automatic rows come from the copy with more matched chapters. A row made by hand in either copy replaces them, the kept copy's first, and a row with a text chapter before "No match". The stored fingerprint is cleared, so the matcher runs again and carries the manual rows over. Points follow only where their chapter keeps the text chapter they were made for.

**Downloads.** The choice is refused while the book's own download is not finished. A finished entry with one row per file loses the rows of the removed files. Finished entries are never verified or resumed.

**No Undo.** The app's `PendingDelete` markers are a crash sweep, not a bin: a delete removes files at once. Keeping gigabytes for an Undo would withhold the space the listener asked for, so the confirmation says that it cannot be undone. Linked files are never deleted.

### D19. Tags from plugins on a result (task 4.24)
An item may carry `tags`, at most 3 of at most 16 characters ("M4B", "MP3"), since host API 1.4. The app's validator in
`golpo_core` decides (`item_tags.dart`) and the SDK repeats it from shared vectors. A tag is dropped, never cut, when it is
empty, too long, a repeat, a badge of Golpo or a price; the item stays, and the plugin log gets one entry per result.
- Style: a filled box without outline or rounded corners, in the secondary text colour, after the badge and the library hint.
  A badge is an outline without a fill, so a plugin cannot draw one, and it cannot use a badge's word either.
- Search results only. The details screen shows no tags: it already names size, chapters and the way to get the book.
- The 10-minute memory of plugin results holds the rows, so it holds the tags. Results of two plugins are not merged: each
  keeps its own tags, and one that is also a library book shows "In your library" beside them.
- The LibriVox plugin tags `MP3` only when the record names an MP3 file for every section; the mock store states its format.

## Risks / Trade-offs

- [iOS background transfers finalise late because decrypt and hand-off need app time] → files show "Finishing" until processed; finalisation runs at next launch; documented in the device checklist.
- [iOS DNS rebinding window on background sessions] → pre-resolve and redirect checks, HTTPS only, allowlist; accepted residual risk, tracked in the security tests.
- [Descriptor lies about size or hash] → hard limits, abort on overrun, verification before library hand-off.
- [A plugin double-charges on retry] → single-use tokens, unknown-outcome handling, duplicate warning, audit record; the store's own idempotency is outside our control.
- [Large-file SHA-256 and decrypt cost battery and time] → isolates, per-file processing, runs only after each file.
- [Play-while-downloading switch from staging to library copy could glitch] → covered by an integration task and the playback fake source contract.
- [Fuzzy duplicate match is wrong] → it only hints and never blocks acquisition.
- [Live Activity limits: about 8 hours of activity life, throttled update budget, and updates are only sent while the app runs; long background downloads may leave a stale bar] -> update only on 1% steps, end the activity cleanly at the limit, re-request when the app returns, and treat the activity as a convenience, never the source of truth.
- [Live Activities can be disabled by the user] -> capability check before start; no progress surface otherwise. The iOS minimum is 16.1, so the OS version is never the reason.
- [While the app is suspended the activity can only change at file boundaries, when the background session wakes the app] -> accepted by the owner and stated in the spec; Cancel on the island opens the app confirmation.
- [Android 15 and later stop a `dataSync` service after about six hours a day] -> `onTimeout` stops the worker, the stored requests stay, and WorkManager runs the work again as plain background work; the entries are not paused, and the notification says "Continues when Android allows" (D13).
- [The extension target needs an Xcode project change and signing] -> the extension task is isolated and model opus; the Dart side is tested with a fake channel.

## Migration Plan

Additive Drift migration registered with the library migration list (new tables only); no data rewrite. Rollback restores the pre-migration database copy made by the library's migration runner. Existing library books are unaffected; entries and records created by this change are removable by dropping the four tables.

## Open Questions

- Exact default of the Wi-Fi-only setting on first launch is "on"; a first-run prompt is not planned.
- Retention period of acquisition records (design assumes indefinite until the user clears history).
- Resolved by the owner: host API 1.0 `getDetails` carries optional `sampleUrl` and `sizeBytes`, and `acquire` takes the confirmation token as a parameter; this change references them by those names.
- Whether download progress should survive plugin removal (current assumption: entries of a removed plugin are cancelled and cleaned up).

## Cross-change note

The native download engines (tasks 3.16 and 3.17) are extended by `add-reference-plugins` tasks 4.19 and 4.20 so that debug builds can reach the mock store through the dev host mapping and development CA. Release builds are unaffected.
