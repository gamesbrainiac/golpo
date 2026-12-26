# Downloads device checklist

Owner-run checks of the downloads capability that only a real device can show: background transfer, restart recovery, storage, network rules and the notification surfaces. Nothing here is automatic: you (or the lead over adb) do each step and write what you saw. These commands are for the owner or the lead to run on a device; the agent who wrote this page ran none of them.

Every check names its scenario as ``Scenario: `name` `` (the name is exactly as in `openspec/changes/add-search-and-downloads/specs/downloads/spec.md`). A tooling test (`tools/guardrails/test/downloads-device-checklist.test.mjs`, run by `make check`) fails when an `@owner-run` scenario of `features/downloads/` is not named in this page, so a new device scenario cannot be forgotten.

## Which platform

- **Part A (checks 1 to 20) is Android only.** It checks the Android background engine (WorkManager and a `dataSync` foreground service) and its queue-summary notification.
- **Part B (checks 21 to 24) is iOS.** The iOS background transfer engine (SRD-317) has its own device checklist in `docs/ios-transfer-engine.md` (12 steps); check 21 points to it. The widget extension is built (task 3.28) and real downloads now drive it (task 3.32, the `golpo/live_activity` channel), so check 22 can run, and check 24 shows the extension with a made-up download. The island's presentations and buttons (task 3.31) are built, so check 23 can run; the Swift rules behind it pass on the Mac (`make test-ios-rules`), but nothing of it has been seen on an iPhone yet.
- **Part B2 (checks 25 to 28)** is the lock screen and screen reader pass: 25 and 26 are Android, 27 and 28 are iOS.
- Part C is the closing "restore the device" list.

## Before you start

- Android device: the Samsung Galaxy Tab S8 (Android 16) for everything. Check 20 needs **Android 15 or later** (the Tab S8 qualifies).
- A Mac with the repo, `adb` and the device on USB. Package names used in every command:
  - store build: `me.nafiulis.golpo`
  - open build: `me.nafiulis.golpo.open` ("Golpo Open"; installs beside the store build)

  Set one in your shell and use it below: `PKG=me.nafiulis.golpo` (or `PKG=me.nafiulis.golpo.open`).
- The real test book: LibriVox "Beacon Second Reader" by James Hiram Fassett (68 chapters, archive.org item `beacon_second_reader_2006_librivox`), downloaded through the LibriVox plugin. Do not use made-up audio. Check 10 needs a few more titles queued behind it: use two more LibriVox books of your choice.
- A stable Wi-Fi connection and mobile data on the device (checks 8 to 10 use both).
- A pen or the notes app: each check has a line for the result. Write "pass" or "fail" and what you saw.
- Log lines quoted in this page come from the engine's own log: `adb logcat -s GolpoTransfer`. Keep it running in a second terminal for the whole run.

## Part A. Android

### A1. Build, install and the engine's self-test

1. **Build and install with the Android background engine (the default).**
   - Scenario: `Backgrounded app continues` (set-up for checks 3 and 4).
   - Device and OS: Galaxy Tab S8, Android 16.
   - The engine is **on by default on Android** (owner decision of 2026-12-26, task 3.45). Every Android build uses it, with no flag, unless it is built with `--dart-define=GOLPO_NATIVE_TRANSFER=0` (or `=false`), which downloads with the Dart engine in the foreground and posts no progress notification. The one rule is `useNativeTransferEngine` in `app/lib/features/downloads/transfer_engine_selection.dart`. (iOS is the other way round: on only with `=1` or `=true`.) So a plain build is the build to test here, and release builds of both editions have the engine too (`make release-android-open`, the store release).
   - **Build WITHOUT the engine** (to compare, or to check that the Dart engine still works): add `--dart-define=GOLPO_NATIVE_TRANSFER=0` to any command below, for example `make run-android-store ARGS="--dart-define=GOLPO_NATIVE_TRANSFER=0"`. A value that is neither `0` nor `false` (a typo such as `off`) leaves the engine ON.
   - Debug builds, so the self-test below has a debuggable build:
     - Hot-reload session, store build: `make run-android-store`. Open build: `make run-android-open`. The session ends when the app is killed (checks 4 and 13 do that), so for those use the APK route.
     - APK route, store build:
       ```
       cd app && fvm flutter build apk --debug --flavor store \
         --dart-define=GOLPO_FLAVOUR=store --dart-define=GOLPO_STORE_SAFE=true
       adb install -r build/app/outputs/flutter-apk/app-store-debug.apk
       ```
       Open build: the same with `--flavor open --dart-define=GOLPO_FLAVOUR=open --dart-define=GOLPO_STORE_SAFE=false --dart-define=GOLPO_RELEASES_REPO=<RELEASES_REPO from tools/versions.env>`, and the file `app-open-debug.apk`.
     - Do not use `make build-android-dev` for this: it is the open build wired to the local mock store, not to real hosts.
   - Steps: install, open the app once, start any download from the LibriVox plugin.
   - Expect: `adb logcat -s GolpoTransfer` shows `<entryId>/<n>: worker started (attempt 1), <count> file(s) stored` and `<entryId>/<n>: foreground service started`, each ONCE for the whole title; every later file logs `<entryId>/<n>: next file, foreground service held`. Soon after the start `<entryId>: files 1 to 20 handed over` and so on up to the last file. A build made with `GOLPO_NATIVE_TRANSFER=0` shows neither, and no notification appears.
   - Result: ______________________

2. **The engine's self-test.**
   - Scenario: `Backgrounded app continues` (the engine under it).
   - What it is: a debug-only run of the engine's pieces one by one, with no UI (`TransferSelfTest.kt`). It does nothing unless the app is debuggable **and** a trigger file exists. It tells you where an engine problem sits when a real download fails.
   - Steps (store build; for the open build use `$PKG` everywhere):
     ```
     PKG=me.nafiulis.golpo
     adb shell run-as $PKG sh -c 'printf "%s\n" \
       "url=https://archive.org/download/beacon_second_reader_2006_librivox/beaconsecondreader_01_fassett_64kb.mp3" \
       "allow=archive.org" "allow=*.archive.org" "allow=*.us.archive.org" \
       > files/golpo-transfer-selftest'
     adb shell am force-stop $PKG
     adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1
     adb logcat -s GolpoTransfer
     ```
     (If the section file name is wrong, take any `.mp3` name from the item's file list on archive.org.) The app renames the trigger to `golpo-transfer-selftest.done` when it reads it, so one trigger runs once. Without a `url=` line only `paths`, `store` and `foreground` run.
   - Expect, one line per stage, each `SELFTEST <stage>: PASS ...`:
     - `SELFTEST begin (host archive.org)` first, `SELFTEST end` last.
     - `paths`: the part-file path as Dart spells it is accepted.
     - `store`: the Keystore-encrypted request saves and loads back unchanged (task 3.42 fixed an earlier failure here; a `FAIL store round trip changed: <fields>` names the fields).
     - `foreground`: first `enqueued`, then (when the work runs) `PASS`: a worker could be promoted to the `dataSync` foreground service. A FAIL line names the exception class: that is what to send to the lead.
     - `dns`: the host resolved to vetted public addresses (it lists `IPv4` or `IPv6` only, never an address).
     - `hop 0` (and `dns 1`, `hop 1`, ... after each redirect): TLS to the vetted address and the answer: `HTTP <status>, length <n>, chunked <bool>`. archive.org usually redirects to a `*.us.archive.org` host first.
     - `get`: `1024 bytes` of the body arrived.
     - A refusal says `refused, <reason>` at the `dns` stage (host not on the allowlist, or a private address).
   - Result (paste the stage lines): ______________________

### A2. Background transfer, recovery, cancel

3. **A background download survives the app being backgrounded.**
   - Scenario: `Backgrounded app continues`
   - Device and OS: Galaxy Tab S8, Android 16, build from check 1.
   - Set-up: Wi-Fi on, notification permission allowed.
   - Steps: download "Beacon Second Reader". When it is at about 10%, press Home. Open another app for two minutes. Pull down the notification shade.
   - Expect: the transfer goes on past many files (percent grows in the shade; the log shows `<id>: foreground service started` once, then `next file, foreground service held` for each file, no `no foreground service` and no `worker stopped`), and the notification shows the title and the percent. Come back: the Downloads tab shows more progress than when you left.
   - Result: ______________________

4. **The app swiped away from recents.**
   - Scenario: `Native finish while app was dead`
   - What should happen: the remaining files were handed to Android at the start, so all of them download without the app (task 3.46). Verifying and adding the book to the library wait for the next start.
   - Steps: start the Beacon download. At about 5% press Home, then Recents, and swipe the app away. Watch the shade and `adb logcat -s GolpoTransfer` until the log says `worker done`. Look at the shade again. Then open the app.
   - Expect while the app is gone:
     - on a device that keeps the process (the log goes on without a gap): `next file, foreground service held` for each file, and the notification stays;
     - on the Tab S8 the swipe ends the process at once. The notification goes with it. Within about a minute Android runs the work again: `<entryId>/<n>: worker started (attempt 2), <count> file(s) stored`, then probably `<entryId>/<n>: no foreground service: ForegroundServiceStartNotAllowedException...` at each file (allowed: Android refuses a new service from the background, the files go on as ordinary work, which Android may stop with `worker stopped (reason 3)` and run again a little later). The file cut off goes on from its bytes: `start: part has <bytes> of <bytes>`;
     - one file after the other to the last: `<id>: completed, <bytes> bytes`, then `<entryId>/67: worker done, nothing left for this title`;
     - the percent in the notification is the whole title's: it never falls back to zero at a new file. When nothing runs any more the notification is gone; none is left standing with an old percent.
   - Expect after you open the app: `recovered: finished <entryId>/<n>, ...` lists the files done meanwhile, no `worker started` follows if all were done, and the book is in the library shortly after. Nothing is fetched twice: `adb logcat -d -s GolpoTransfer | grep -o '[^ ]*: completed' | sort | uniq -d` prints nothing.
   - If you open the app before the end: `stop requested`, `recovered: finished ...`, then a new `worker started` at the first file not finished, and it goes on.
   - Then the same with the process killed (task 3.46). Start another download of the book, press Home, and in a debug build run `adb shell run-as $PKG kill -9 $(adb shell pidof $PKG)`. Do not open the app. Expect:
     - within a few minutes `worker started (attempt 2), <count> file(s) stored`. Then either `foreground service started` or a line with `no foreground service: ...`. `foreground service held` never appears after a refusal, unless `foreground service started` came in between;
     - when Android cuts the network: `<id>: network failure without the app; the title is kept and tried again later`, `worker ends and runs again`, then, after a wait of some seconds to a few minutes (Android batches the timer; a request for the service refused about once a minute with `BackgroundServiceStartNotAllowedException` is harmless), `worker started (attempt <n>)` and `start: part has <bytes> of <bytes>` with the bytes it had. The notification is gone during the wait;
     - in the end `worker done, nothing left for this title` after the last file. It gives up only after 10 runs in a row without a new byte, or 50 in all;
     - no `stopped by the foreground time limit`, also when the system log says `FGS (dataSync) timed out` before `worker started`.
   - Result: ______________________

5. **Restart recovery: process killed mid-file.**
   - Scenario: `Process killed mid-file`
   - Steps: start the Beacon download. At about 40%: `adb shell am force-stop $PKG` (this also stops the work, unlike a swipe). Wait a minute, then open the app.
   - Expect: the entry shows its saved progress, goes on from there (the log shows a new `worker started` and the file's length continues, not from zero) and completes. No failure shows.
   - Result: ______________________

6. **Restart recovery: reboot with a paused and an active entry.**
   - Scenario: `Reboot`
   - Steps: queue two books. Pause one from its row. With the other active, reboot the tablet (`adb reboot`), unlock it once, open the app.
   - Expect: the paused entry is still Paused; the active one resumes by itself when the network allows.
   - Result: ______________________

7. **Cancel, then download again.**
   - Scenario: `Cancel asks first` and `Cancel removes everything`
   - Steps: start the Beacon download. At about 20% tap "Cancel download" on its row: a confirmation "Cancel <title>?" with "The part already downloaded will be deleted." appears. Tap "Keep downloading": nothing changes. Tap "Cancel download" again and confirm. Look at the Downloads footer (storage summary) and the log. Then download the same book again.
   - Expect: nothing is deleted before you confirm. After you confirm the entry is gone, the "in progress" bytes in the footer drop to zero, and the notification goes. The second download starts from zero (log: a new `worker started (attempt 1)`) and completes; the book plays from the library.
   - Result: ______________________

8. **Low storage.**
   - Scenarios: `Not enough space to start`, `Space runs out mid-file`, `Space freed`
   - Set-up: note the free space the Downloads footer shows. Fill the data partition so only a small margin is left (the book is about 90 MB; the app wants the remaining bytes plus 10% free). For example, with `F` MB free and a wish to leave 40 MB: `adb shell dd if=/dev/zero of=/sdcard/Download/golpo-filler.bin bs=1M count=$((F-40))`. **This file is removed in Part C.**
   - Steps and expect:
     1. Enqueue the Beacon book with only 40 MB free. It is not started, the entry shows Needs attention with a line `Needs <size>, <size> free` and the action "Manage storage".
     2. Delete the filler (`adb shell rm /sdcard/Download/golpo-filler.bin`), return to the app (or tap the action that reads free space again). The entry resumes by itself.
     3. For the mid-file case: leave about 120 MB free, start the download, and fill the rest while a file transfers. The entry stops with the storage message ("There is not enough storage left. Free some space, then retry.") and keeps its part data. Free the space again: it resumes.
   - Result: ______________________

9. **Wi-Fi only.**
   - Scenarios: `Cellular blocks start`, `Wi-Fi arrives`, `Wi-Fi lost mid-file`
   - Set-up: Settings > downloads: "Download over Wi-Fi only" on (the default).
   - Steps: turn Wi-Fi off, leave mobile data on, and enqueue a book. Turn Wi-Fi on. Start another book on Wi-Fi and turn Wi-Fi off at about 30%.
   - Expect: the first entry shows "Waiting for Wi-Fi" and no transfer starts (log: no `worker started`). When Wi-Fi comes back it starts without a tap. In the second case the partial data stays and the entry shows "Waiting for Wi-Fi".
   - Result: ______________________

10. **"Download now on cellular".**
    - Scenario: `One-off override`
    - Steps: with Wi-Fi off and mobile data on, an entry shows "Waiting for Wi-Fi". Tap "Download now on cellular" on that row.
    - Expect: that entry transfers on mobile data. Settings still shows "Download over Wi-Fi only" on, and the next entry you add waits again.
    - Result: ______________________

### A3. The queue-summary notification

Set-up for checks 11 to 16: the Beacon book downloading, with two more titles queued behind it so the notification has a queued count; "Download progress" on in Settings > Notifications (it is on by default); the notification permission allowed. On Android 13 and later the permission is asked once at the first download, without blocking it.

To read the notification from a computer: `adb shell dumpsys notification --noredact | grep -B2 -A25 "pkg=$PKG"` (the title, the text and the actions show there).

11. **Summary content.**
    - Scenario: `Summary content`
    - Expect: one notification in the channel "Download progress" (low importance, silent) showing the current title ("Beacon Second Reader"), a progress bar, and a line such as `42% · 210 MB of 500 MB · 12 min left · 2 queued` (the code writes percent, `<done> of <total>`, time left and `<n> queued`, joined by " · "; the time left appears after a few seconds of measuring). Actions: "Pause" and "Cancel". The line updates about twice a second at most.
    - Result: ______________________

12. **One notification for many files.**
    - Scenario: `One notification for many files`
    - Steps: watch the shade through at least three chapter files finishing (the Beacon book has 68; each finishes in seconds).
    - Expect: the same single notification updates. None is added per file or per title. (Check the dump: one entry for the package in the "Download progress" channel with id 3160.)
    - Result: ______________________

13. **Lock screen shows titles and counts only.**
    - Scenario: `Summary content` (lock screen part; design D16)
    - Steps: lock the tablet while a download runs and wake the screen.
    - Expect: the notification shows the title, percent and counts ("2 queued"). It never shows a link, a query or a credential, whatever the source (the code removes link-like words before posting).
    - Result: ______________________

14. **Pause and Resume from the notification with the app in the background.**
    - Scenario: `Pause from the notification`
    - Steps: press Home. Tap "Pause" on the notification. Wait ten seconds. Tap "Resume".
    - Expect: all active transfers stop (the log shows `queue button pause: sent to the app` and `worker stopped`) and the notification becomes a paused one with the text "Paused" and the actions "Resume" and "Cancel" (it is a separate, not ongoing, notification, id 3161). The part data stays. Tap "Resume": the same entries go on from where they stopped, and the Downloads tab shows them Active again.
    - Result: ______________________

15. **Pause with the app swiped away.**
    - Scenario: `Pause from the notification`
    - Steps: start the Beacon download. Swipe the app away from Recents and check that the notification still moves. Tap "Pause" on it.
    - Expect: the log line `queue button pause: paused N transfer(s) without the app` (N is the number of titles stopped, each with all its files), and the notification shows "Paused". The transfers stay stopped (they are not restarted by the system), also when Android ends the process before you open the app. Open the app: the entries show **Paused** (not Active), with their saved progress. "Resume" in the notification, with no app running, opens the app instead (the log shows `queue button resume: kept for the app`); then tap Resume on the row, or in the notification once the app is up.
    - Result: ______________________

16. **Cancel opens the app's own confirmation.**
    - Scenario: `Cancel from the notification asks first`
    - Steps: with the app in the background, tap "Cancel" on the notification (once while the notification shows "Pause", once while it shows "Resume").
    - Expect: the app comes to the front on the Downloads tab with the confirmation "Cancel <title>?". Nothing is cancelled before you confirm (the log has no `cancel`; the percent keeps moving). Tap "Keep downloading": the download goes on. Repeat and confirm: that entry is cancelled and its part data deleted. The button needs this install's own notification: a launch with the same extras from another app is ignored (log `queue button: refused (not this install's notification)`; you need not test that).
    - Result: ______________________

17. **Download progress off: the minimal notification.**
    - Scenarios: `Progress type off`, `Android foreground requirement`
    - Steps: Settings > Notifications, turn "Download progress" off while a download runs.
    - Expect: the transfer goes on. The notification is replaced by the minimal one Android requires of a foreground service: title "Golpo", text "Downloading in the background", no progress bar, no buttons. No title of your books shows. Turn the switch on again: the full notification returns. With no transfer running and the switch off, nothing is posted.
    - Result: ______________________

18. **Notification permission refused.**
    - Scenario: `Permission denied`
    - Set-up: Android 13 or later. Refuse the permission when asked at the first download, or, on an installed app, `adb shell pm revoke $PKG android.permission.POST_NOTIFICATIONS` (and see Part C).
    - Steps: start the Beacon download, press Home, wait a minute, come back.
    - Expect: the download went on and no notification shows. The Downloads tab shows the one line "Notifications are off." with the link "Open system settings", which opens the app's page in the Android settings. The log may show `queue notification not shown: SecurityException`. Allow the permission there and come back: the line goes.
    - Result: ______________________

19. **The queue empties: notification gone, service stopped.**
    - Scenario: `Queue empties`
    - Steps: let the last title finish (or cancel the last entries). Pull the shade. Then run `adb shell dumpsys activity services $PKG`.
    - Expect: the progress notification is gone (a finished notification may show if "Download finished" is on; that is a different one). The dump lists no running `androidx.work.impl.foreground.SystemForegroundService` of the package (it prints `(nothing)` or no service for the package, and not `isForeground=true`). Run it once during a download too, to see what it looks like with the service up.
    - Result: ______________________

### A4. The Android 15 `dataSync` time limit

Android 15 limits a `dataSync` foreground service to about six hours a day. The engine's notification is such a service.

**What the code does** (`QueueNotification.kt` `ForegroundTimeLimit` and `WorkStopHandler`, `TransferWorker.kt`, `QueueNotifications.kt`):

1. When the limit is used up Android calls `onTimeout` of WorkManager's foreground service, which stops the workers with the stop reason "foreground service timeout". The engine does **not** pause the entries.
2. The worker logs `<id>: worker stopped (reason -128)`, the engine remembers that the limit is used up (a flag in the app's private preferences, kept across processes), tells the app, and logs `<id>: stopped by the foreground time limit; resumes as plain work`.
3. WorkManager runs the work again. The request and part file were kept, so it continues from the part file. Because a second `dataSync` service is not allowed until the user opens the app, the worker does not ask for the foreground: it logs `<id>: worker started (attempt 2)` then `<id>: no foreground service: time limit used up until the app is opened`, and transfers as ordinary background work.
4. The notification text gets the extra words "Continues when Android allows".
5. Opening the app (it returns to the foreground) clears the flag and the words, and at its next file the worker is promoted to the foreground service again (`foreground service started`).

**Commands** (taken from the implementer's report of SRD-327, from Google's testing instructions for the time limit; **not run by the agent who wrote this page, and not verified here**). Run them on an Android 15 or later device, with `PKG` set:
```
# shorten the limit for a test
adb shell am compat enable FGS_INTRODUCE_TIME_LIMITS $PKG
adb shell device_config put activity_manager data_sync_fgs_timeout_duration 60000

# undo
adb shell am compat reset FGS_INTRODUCE_TIME_LIMITS $PKG
adb shell device_config delete activity_manager data_sync_fgs_timeout_duration
```
`60000` is 60 seconds. The first pair of commands may need the app to be restarted (`adb shell am force-stop $PKG`) before the limit applies. Do the undo commands in Part C even if the check failed.

20. **The time limit stops the foreground service; the transfer goes on.**
    - Scenario: `Update budget exhausted or time limit reached` (the spec names this scenario for iOS; Android's equivalent is described in design Risks. There is no Android scenario in the spec).
    - Device and OS: Android 15 or later (Tab S8, Android 16).
    - Steps: run the two shortening commands. Start the Beacon book (keep the app in the background after the first percent). Wait just over 60 seconds. Watch `adb logcat -s GolpoTransfer` and the shade. Then open the app. Then run the undo commands.
    - Expect:
      - no crash and no "app keeps stopping" dialog (a foreground service that fails to stop in time would crash the app);
      - the log lines of items 2 and 3 above, in that order;
      - the notification now carries the text "Continues when Android allows" next to the usual line;
      - the transfer keeps moving as ordinary work (the percent still grows, possibly more slowly or in bursts) and is not Paused in the Downloads tab;
      - when you open the app the words "Continues when Android allows" go and at the next file the log shows `foreground service started` again.
    - Result: ______________________

## Part B. iOS

21. **iOS background transfer.**
    - Scenario: `Backgrounded app continues`
    - Device and OS: an iPhone with iOS 16.1 or later (17 or later preferred), debug build installed with the flag, see `docs/ios-transfer-engine.md`.
    - Steps and expect: the 12-step "Device checklist (owner, iPhone, debug build with the flag)" at the end of `docs/ios-transfer-engine.md` (install, self-test, download with the app in front, locked phone, force-quit, resume data, Wi-Fi only with "Download now on cellular", reboot, app update, cancel, no secrets in the log). Do those twelve steps as written; this page does not repeat them. The scenario's own rule: with the app left during a download the transfer continues (the system moves the bytes with the app suspended).
    - Result: ______________________

Check 22 runs real downloads through the Live Activity (task 3.32). Check 23 checks the island's presentations and buttons (task 3.31) with a real download and needs the same set-up as check 22.

22. **Lock screen Live Activity (task 3.32). Can run once the iOS engine is on (check 21's build).**
    - Scenario: `Lock screen and island`
    - Device and OS: an iPhone with a Dynamic Island, iOS 17 or later. Live Activities allowed for Golpo. A debug build with the flag, as in check 21 (with the Dart engine the activity only follows downloads while the app is open).
    - Set-up: Beacon download plus two more queued. Settings > Notifications > "Download progress" on.
    - Steps: start the download in the app, lock the phone. Then, one at a time:
      1. unlock, open the app, lock again: the percent on the lock screen has caught up;
      2. leave the app (home screen) for a minute, with a book of several files: the bar moves only when a file completes;
      3. swipe the activity away on the lock screen, open the app: no new one appears while this queue goes on; when the queue is empty and you start a new download, one appears again;
      4. turn "Download progress" off in Settings while it runs: it disappears at once and the download goes on; turn it on: it does not come back until the next download;
      5. let a download finish with the app open: the lock screen shows the title "Ready to play" for a few seconds and the activity ends; a cancel or a failure ends it at once;
      6. force-quit the app during a download and open it again: there is one activity, not two (or none, if the download is gone);
      7. Settings > Golpo > Live Activities off, start a download: nothing is shown and it downloads normally.
    - Expect: the lock screen shows the title, a progress bar, the percent and "2 queued", and the Dynamic Island shows compact progress; no link, account name or plugin message anywhere. (The 8 hour limit is not worth waiting for: the Dart tests cover it with a fake clock; the activity is renewed in front after 7 h 45 min.)
    - Result: ______________________

23. **Dynamic Island presentations.** Eight scenarios, each its own line below. Device: iPhone with a Dynamic Island (14 Pro or later) unless a line says otherwise. Set-up: as check 22 (Beacon download plus two more queued, a debug build with the flag). Nothing here was seen on a device when it was written; write what you see under Result.
    - Scenario: `Compact presentation`. A download at 64% and no other live activity; leave the app. Expect: the Golpo mark on the leading side and a progress ring with "64%" on the trailing side.
      Result: ______________________
    - Scenario: `Minimal presentation`. Another app also has a live activity (a timer or a music app). Expect: Golpo's activity shows only the progress ring.
      Result: ______________________
    - Scenario: `Expanded presentation with actions`. iOS 17 or later; touch and hold the island. Expect: title, queued count, progress bar, bytes, time left, Pause and Cancel; tapping Pause pauses the download without opening the app.
      Result: ______________________
    - Scenario: `Cancel from the island`. iOS 17 or later; tap Cancel in the expanded island. Expect: the app opens its cancel confirmation and nothing is cancelled before you confirm.
      Result: ______________________
    - Scenario: `Expanded presentation without actions`. iOS 16.1 to 16.6 (an older iPhone with an island is not possible; use iOS 16.1 on an iPhone 14 Pro); touch and hold. Expect: the same information with no buttons, and tapping it opens the Downloads tab (task 3.47: the activity carries one fixed address that the system hands to the app; no URL scheme is registered).
      Result: ______________________
    - Scenario: `Download finishes`. A download is shown in the activity; let it finish with the activity visible. Expect: the island briefly expands with the title, "ready to play" and a Play action on iOS 17 or later.
      Result: ______________________
    - Scenario: `Screen reader`. VoiceOver on; focus the island. Expect: it announces the title, percent complete and the available actions.
      Result: ______________________
    - Scenario: `Device without a Dynamic Island`. An iPhone without one (iPhone 13 or SE); run a download. Expect: only the lock screen presentation is used.
      Result: ______________________
    - Extra checks while you are on this one (task 3.31). Each is a yes or no under Result of the line it belongs to:
      1. Pause (iOS 17 or later): tap it; the app does not open and the Downloads tab shows that title paused. The button now reads Resume; tap it: the download goes on. (If the app was suspended, the island can lag until the next file finishes; the Downloads tab is the truth.)
      2. Cancel (iOS 17 or later): tapping it opens Golpo on the Downloads tab with "Cancel <title>?". Choose "Keep" (or the dismiss choice): the download goes on. Do it again and confirm: it is cancelled. Do it with two titles in the queue and press while the island shows the *first*: the question names the first title, never the second.
      3. Play: let the download finish with the app in the background. The island expands briefly (a short alert sound is played) with "Ready to play" and the title, a Play button on iOS 17 or later; tap it: Golpo opens and the book plays. On iOS 16.1 to 16.x there is no Play button. The finished state leaves after about 5 seconds.
      4. Tap on the island (compact, minimal and expanded, away from the buttons) and on the lock screen activity, any iOS version: Golpo opens on the Downloads tab. Do it once with the app in the background and once after force-quitting it (a cold start; the download goes on if the iOS engine is on). Expect no error page and no flash of another screen. This is the one guess left in task 3.47: that the system hands the address to an app that registers no URL scheme. If the tap only opens Golpo on the screen it was on, say so.
      5. VoiceOver on, focus the expanded island: it says "Downloading, <title>", then the percent, sizes, time left and queue in words, then "Actions: Pause <title>, Cancel <title>"; swiping on reaches the two buttons, which read "Pause <title>" and "Cancel <title>". On iOS 16.1 to 16.x there is no "Actions" part.
      6. Nothing on the island, lock screen or in VoiceOver shows an address, an account name, a plugin name or message, or a price.
      7. A made-up sample (check 24) shows buttons on iOS 17, but they act on no real download: Pause changes nothing, and Cancel opens Golpo but asks no question (its entry does not exist).
    - Result of the extra checks: ______________________

24. **The Live Activity extension on a real iPhone (sample, task 3.28).** Can run now, with or without a download (the sample is a debug-build launch argument; since task 3.32 a real download uses the same activity, so end the sample with `end` before a real one). It draws a made-up download ("Beacon Second Reader", 64%, 2 queued), so no download is needed. The looks were checked in the simulator; only an iPhone proves that a signed app starts the extension, the always-on and StandBy looks, the light of a real screen and how VoiceOver reads it.
    - Device and OS: any iPhone with iOS 16.1 or later; with a Dynamic Island for the island lines. If you have one, an iOS 16.1 iPhone as well: that version uses an older system call the simulator here cannot run.
    - Set-up, once, with your Apple account: open `app/ios/Runner.xcworkspace` in Xcode, choose your team under Signing & Capabilities for the target `Runner` **and** for the target `GolpoDownloadsActivity`. Xcode registers the second id, `me.nafiulis.golpo.LiveActivity`, itself. No capability has to be added. Do not commit the team id Xcode writes into the project.
    - Steps: install a debug build (`cd app && fvm flutter run -d <iPhone>`), then start it with the sample: `xcrun devicectl device process launch --device <udid> --terminate-existing me.nafiulis.golpo -- -GolpoLiveActivitySample downloading`. Go to the home screen, touch and hold the island, lock the phone. Repeat with `paused`, `needsAttention`, `finished` and `unknownSize`; `end` removes it.
    - Expect:
      - lock screen: the Golpo mark, the title, "Downloading", 64%, a bar, "135 MB of 210 MB · 12 min left" and "2 queued"; the text is readable with a light and a dark wallpaper, on the dimmed always-on screen and in StandBy;
      - two minutes after the sample started, "12 min left" goes (the app no longer updates it);
      - island: the mark on one side, a ring with "64%" on the other; touched and held, the same facts as the lock screen, and on iOS 17 or later Pause and Cancel (the sample's entry does not exist: Pause changes nothing, Cancel only opens Golpo), on iOS 16.1 to 16.x no buttons;
      - `paused` says "Paused" with a pause sign, `needsAttention` says "Needs attention" and "Open Golpo to continue", `finished` says "Ready to play", `unknownSize` shows no bar and no percent;
      - VoiceOver on: the lock screen activity is read as one sentence, "Downloading, Beacon Second Reader, 64 percent, 135 megabytes of 210 megabytes, 12 minutes left, 2 queued";
      - Settings > Golpo > Live Activities off, then the sample again: nothing is shown and the app opens as usual.
    - Result: ______________________

## Part B2. What shows on a locked screen, and what a screen reader says (task 3.30)

What is shown outside the app is one rule (`app/lib/features/downloads/outside_app_text.dart`): titles, counts, sizes, a percent, a time left and Golpo's own fixed words, nothing else. The phone tests (`notification_privacy_test.dart`, the Kotlin and Swift rule checks) prove the texts; only a real device shows what the system does with them. Checks 25 and 26 are Android (Tab S8), checks 27 and 28 are iOS.

25. **Android lock screen shows titles and counts, and nothing private.**
    - Scenario: `No private content on the lock screen`.
    - Device and OS: Android 16 (Tab S8), screen lock on, "Notifications on lock screen" set to "Show conversations, default and silent" (the default), and once with "Hide sensitive content".
    - Set-up: be signed in to a plugin with an account (for example Premiumize in the Debrid plugin). Queue the Beacon book and two more. Let one other book finish while the screen is off, and sign the account out to get a "needs attention" notification.
    - Steps: lock the screen; wake it without unlocking; read the progress, finished and needs-attention notifications.
    - Expect: the title, percent, "210 MB of 500 MB", "12 min left" and "2 queued"; the finished one says "<title> is ready"; the attention one is Golpo's own sentence ("Sign in to the source to continue."). No account name, e-mail, plugin name inside a message, address, file path or credit count anywhere. With "Hide sensitive content" nothing is lost or blanked wrongly: the notifications are public by design (titles only), so they show in both modes.
    - Result: ______________________

26. **Android: TalkBack reads the notification as one sentence and each button names its title.**
    - Scenario: `Notification actions are accessible`.
    - Device and OS: Android 16 (Tab S8) with TalkBack on.
    - Steps: start the Beacon book, background the app, pull the shade. Swipe through the progress notification and its buttons. Pause it from the shade, then swipe again. Let a book finish and swipe to its "Play" button; sign out an account to get "Sign in".
    - Expect: when the notification first appears TalkBack announces "Downloading Beacon Second Reader, 42 percent, 210 megabytes of 500 megabytes, 12 minutes left, 2 queued" (the notification's ticker; later updates do not announce again). The buttons read "Pause Beacon Second Reader" (cut after about 24 characters on the button, for example "Pause Beacon Second Rea…"), "Cancel …", then "Resume …" after a pause; "Play …"; "Sign in to continue …". If TalkBack says only "Pause", the system dropped the button text and this check fails. Percent is spoken as words, never as "42 percent sign" or "M B".
    - Result: ______________________

27. **iOS: lock screen Live Activity and notifications hold titles and counts only.**
    - Scenario: `No private content on the lock screen`.
    - Device and OS: iPhone on iOS 17 or later, Face ID or passcode on, Settings > Notifications > Golpo > Show Previews "When Unlocked" and once "Always".
    - Steps: start the Beacon book with an account signed in; lock the phone. Read the Live Activity. Let a book finish and read its banner.
    - Expect: the Live Activity shows the title, bar, percent, sizes, time left and "2 queued" only. The banner says "<title> is ready". With "When Unlocked" iOS hides the banner text itself (that is the system's own privacy setting and is fine). Nothing else (no address, account, plugin text) at any setting.
    - Result: ______________________

28. **iOS: VoiceOver reads the Live Activity as a label and a value.**
    - Scenario: `Notification actions are accessible`.
    - Device and OS: iPhone on iOS 17 or later with VoiceOver on.
    - Steps: start the Beacon book, lock the phone, touch the Live Activity on the lock screen; also in the Dynamic Island (compact and minimal) on a Dynamic Island phone.
    - Expect: label "Downloading, Beacon Second Reader", value "42 percent, 210 megabytes of 500 megabytes, 12 minutes left, 2 queued". The finished notification's "Play" button reads "Play" (iOS fixes a button's text when the app starts, so it cannot name the title; its notification does). Android names the title in the button; iOS cannot.
    - Result: ______________________

29. **iOS simulator: the extension-absent journey (task 3.7 of add-open-distribution).** OPEN: not run yet; needs a Mac with Xcode and a simulator.
    - Scenarios: `Extension removed` and `Build tested without extension` (open-distribution-ios).
    - Steps:
      1. `make build-ios-open` (the app is at `app/build/ios/iphonesimulator/Runner.app`).
      2. `tools/ios/without-extension.sh app/build/ios/iphonesimulator/Runner.app "$TMPDIR/golpo-no-ext"`. It copies the app, removes `PlugIns/GolpoDownloadsActivity.appex` from the copy and prints the path. Check `ls "$TMPDIR/golpo-no-ext/Runner.app/PlugIns"` does not list the extension.
      3. Boot an iPhone simulator on iOS 17 or later. `xcrun simctl install booted "$TMPDIR/golpo-no-ext/Runner.app"` and `xcrun simctl launch booted me.nafiulis.golpo.open`.
      4. Import the Beacon Second Reader book, start its download in the app, background the app (Home), come back, let it finish. Then start a second download and pause it from the Downloads tab.
      5. `xcrun simctl spawn booted log stream --predicate 'subsystem CONTAINS "golpo"'` in a second terminal during step 4 (or read `log show --last 5m`).
    - Expect: the download starts, moves and finishes; the Downloads tab shows its progress. No Live Activity or Dynamic Island appears at any point (lock the simulator with Cmd-L during the download to look). No error, banner, dialog or snackbar about it. Settings > Notifications has no "Download progress" row, but "Download finished" and "Needs attention" are there; a finished download still posts its "is ready" notification. The log has `live activity: not in this app` once (Dart) and nothing about an activity being started; `availability` is not asked again after the first answer.
    - Then repeat steps 3 and 4 with the untouched app (`Runner.app` as built): the Live Activity appears and the "Download progress" row is in Settings.
    - Also: with the untouched app, Settings > Golpo > Live Activities off (simulator settings): no activity, no error, the download goes on, "Download progress" row stays.
    - Result: ______________________

## Part C. Restore the device

Do this when you finish, even after a failed check. Each line says which check changed the setting.

- **Time limit (check 20):**
  ```
  adb shell am compat reset FGS_INTRODUCE_TIME_LIMITS $PKG
  adb shell device_config delete activity_manager data_sync_fgs_timeout_duration
  ```
  Check the value is gone: `adb shell device_config get activity_manager data_sync_fgs_timeout_duration` prints `null`.
- **Filler file (check 8):** `adb shell rm /sdcard/Download/golpo-filler.bin`. Check free space in the Downloads footer.
- **Notification permission (check 18):** if you revoked it with adb, `adb shell pm grant $PKG android.permission.POST_NOTIFICATIONS`, or allow it in the app's page in the Android settings.
- **"Download progress" switch (check 17):** Settings > Notifications, turn it on again (it is on by default).
- **"Download over Wi-Fi only" (checks 9 and 10):** Settings > downloads, leave it on (the default). A per-plugin "Any network" override, if you set one, goes back to the plugin's default.
- **Wi-Fi and mobile data (checks 9, 10):** turn Wi-Fi on again; turn off mobile data if you turned it on only for the check.
- **Self-test files (check 2):** the trigger is renamed to `golpo-transfer-selftest.done`; remove it with `adb shell run-as $PKG rm -f files/golpo-transfer-selftest files/golpo-transfer-selftest.done`.
- **Downloaded test books and queued entries:** cancel what is left in the Downloads tab (confirm each), and delete the Beacon book from the library if you do not want it.
- **The debug build:** uninstall it (`adb uninstall $PKG`) if the tablet should go back to a release build. The engine setting lives in the build you installed (on by default, off only with `GOLPO_NATIVE_TRANSFER=0`), so nothing else changes it.
- **iOS (Part B):** turn Live Activities and notifications back to what they were for Golpo in Settings; delete the test downloads.

## When you finish

- Send the lead the filled-in results and the app version. Give the lines of `adb logcat -s GolpoTransfer` around any failed step (they hold ids and host names, never a link or a key).
- If a step fails, write what was on the screen and the minute it happened.
